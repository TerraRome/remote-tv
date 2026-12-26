import 'dart:async';
import 'dart:typed_data';

import 'package:injectable/injectable.dart';

import '../../constants/android_tv_constants.dart';
import '../../discovery/device_identity.dart';
import '../../enums/connection_state.dart';
import '../../enums/remote_command.dart';
import '../../logger/app_logger.dart';
import '../driver_exception.dart';
import '../models/driver_connection.dart';
import '../models/driver_device.dart';
import '../models/driver_pairing_session.dart';
import 'pairing/android_tv_pairing_session.dart';
import 'pairing/certificate_manager.dart';
import 'pairing/client_certificate_generator.dart';
import 'pairing/rsa_public_numbers.dart';
import 'remote/android_tv_remote_session.dart';
import 'transport/secure_tls_transport.dart';

/// Manages the Android TV remote (v2) connections.
///
/// Both ports need mutual TLS with the same per-device client certificate, and
/// each connection owns its own transport (the frame codec buffers bytes, so a
/// shared instance would mix streams).
@singleton
class AndroidTvConnectionManager {
  AndroidTvConnectionManager({required CertificateManager certificates})
    : _certificates = certificates;

  final CertificateManager _certificates;

  AndroidTvRemoteSession? _remote;
  _Attempt? _attempt;
  AndroidTvPairingSession? _pairingSession;
  DriverDevice? _pairingDevice;

  DriverDevice? _connectedDevice;
  (String, String, int)? _connectedTarget;
  DateTime? _connectedAt;
  bool _disposed = false;

  final _connectionStateController =
      StreamController<TvConnectionState>.broadcast();

  Stream<TvConnectionState> get connectionState =>
      _connectionStateController.stream;

  bool get isConnected =>
      _remote?.stage == AndroidTvRemoteStage.ready && _connectedDevice != null;

  DriverDevice? get connectedDevice => _connectedDevice;

  /// Connect to the device's remote-control port (6466) using the certificates
  /// stored at pairing time. One attempt; retrying is the caller's job.
  ///
  /// Calls for the same target share one attempt; a call for another target
  /// cancels the one in flight.
  ///
  /// Reconnects only: pairing is never attempted here. If the TV rejects our
  /// client certificate, [DriverPairingRequiredException] is thrown and the
  /// caller must run the pairing flow.
  Future<DriverConnection> connect(DriverDevice device) {
    AppLogger.d(
      '[AndroidTvConnMgr] connect() ${device.ipAddress}:${device.port}',
    );
    if (_disposed) throw StateError('Connection manager disposed');

    final port = device.port == 0 ? AndroidTvConstants.remotePort : device.port;
    final target = (device.id, device.ipAddress, port);

    final pending = _attempt;
    if (pending != null && pending.target == target) return pending.future;
    if (isConnected && _connectedTarget == target) {
      return Future.value(_connectionFor(device));
    }

    _cancelAttempt();
    final attempt = _attempt = _Attempt(target);
    return attempt.future = _open(attempt, device, port).whenComplete(() {
      if (identical(_attempt, attempt)) _attempt = null;
    });
  }

  Future<DriverConnection> _open(
    _Attempt attempt,
    DriverDevice device,
    int port,
  ) async {
    await _dropRemote();
    attempt.throwIfCancelled();

    // A stored server certificate is what makes this a reconnect. Without it we
    // have no proof this device was ever paired, so say so instead of silently
    // doing a full pairing handshake.
    if (!_certificates.isPaired(device.id) ||
        _certificates.loadServerCertificate(device.id) == null) {
      throw DriverPairingRequiredException(
        'Device ${device.id} has no stored certificate; pair it first',
      );
    }

    // Never generate here: a new identity is useless until the TV pairs it.
    final SecureTlsTransport transport;
    try {
      transport = SecureTlsTransport(
        clientCertificatePem: _certificates.loadCertificate(device.id),
        privateKeyPem: await _certificates.loadPrivateKey(device.id),
      );
    } catch (e) {
      throw DriverPairingRequiredException(
        'The identity for ${device.id} is lost; pair it again',
        cause: e is Exception ? e : null,
      );
    }
    attempt.throwIfCancelled();

    _emit(TvConnectionState.connecting);
    final session = attempt.session = AndroidTvRemoteSession(
      transport: transport,
      stageTimeout: AndroidTvConstants.remoteStageTimeout,
      keepaliveTimeout: AndroidTvConstants.remoteKeepaliveTimeout,
    );
    session.onClosed = (_) => _onSessionClosed(session);
    try {
      await session.start(host: device.ipAddress, port: port);
      attempt.throwIfCancelled();
      // It may have died between remote_start and here.
      if (session.stage != AndroidTvRemoteStage.ready) {
        throw const DriverConnectionException('Connection lost');
      }
    } catch (e, s) {
      await session.close();
      attempt.throwIfCancelled();
      AppLogger.w('[AndroidTvConnMgr] connect failed', e, s);
      _emit(TvConnectionState.failed);
      if (e is DriverException) rethrow;
      throw DriverConnectionException(
        'Failed to connect to ${device.ipAddress}:$port: $e',
        cause: e is Exception ? e : null,
      );
    }

    _remote = session;
    _connectedDevice = device;
    _connectedTarget = attempt.target;
    _connectedAt = DateTime.now();
    _emit(TvConnectionState.connected);
    AppLogger.i('[AndroidTvConnMgr] connected to ${device.ipAddress}:$port');
    return _connectionFor(device);
  }

  /// Drop the connection if the TV has been silent for longer than
  /// [maxSilence]; a frozen process does not see its socket die.
  Future<void> dropIfStale({
    Duration maxSilence = const Duration(seconds: 10),
  }) async {
    final heard = _remote?.lastReceivedAt;
    if (heard == null || DateTime.now().difference(heard) <= maxSilence) return;
    await _dropRemote();
  }

  void _cancelAttempt() {
    final attempt = _attempt;
    _attempt = null;
    if (attempt == null) return;
    attempt.cancelled = true;
    unawaited(attempt.session?.close());
  }

  void _onSessionClosed(AndroidTvRemoteSession session) {
    if (!identical(_remote, session)) return;
    _clearRemote();
    _emit(TvConnectionState.disconnected);
  }

  Future<void> _dropRemote() async {
    final session = _remote;
    if (session == null) return;
    _clearRemote();
    _emit(TvConnectionState.disconnected);
    await session.close();
  }

  void _clearRemote() {
    _remote = null;
    _connectedDevice = null;
    _connectedTarget = null;
    _connectedAt = null;
  }

  void _emit(TvConnectionState state) {
    if (!_connectionStateController.isClosed) {
      _connectionStateController.add(state);
    }
  }

  DriverConnection _connectionFor(DriverDevice device) {
    final at = _connectedAt ?? DateTime.now();
    return DriverConnection(
      deviceId: device.id,
      driverId: 'android_tv',
      state: 'connected',
      sessionToken: 'session_${device.id}_${at.millisecondsSinceEpoch}',
      connectedAt: at,
      lastActivityAt: at,
    );
  }

  /// Run the pairing handshake on 6467 up to the point where the TV displays
  /// the code.
  ///
  /// The session is kept in memory because the TV certificate captured during
  /// the handshake is needed to compute the secret, and because the socket must
  /// stay open between [pair] and [submitPin].
  Future<DriverPairingSession> pair(DriverDevice device) async {
    if (_disposed) throw StateError('Connection manager disposed');

    await _closePairingSession();
    // A new identity is stored only once we know this is not another TV.
    final stored = await _certificates.loadIdentity(device.id);
    final identity =
        stored ??
        ClientCertificateGenerator.generate(AndroidTvConstants.clientName);
    final transport = SecureTlsTransport(
      clientCertificatePem: identity.certificatePem,
      privateKeyPem: identity.privateKeyPem,
    );
    final session = AndroidTvPairingSession(
      transport: transport,
      clientCertificatePem: transport.clientCertificatePem,
      stageTimeout: AndroidTvConstants.pairingStageTimeout,
      userTimeout: AndroidTvConstants.pairingUserTimeout,
    );
    try {
      await session.start(
        host: device.ipAddress,
        port: AndroidTvConstants.pairingPort,
      );
      _refuseAnotherTv(device.id, session.serverCertificateDer);
      if (stored == null) {
        await _certificates.saveIdentity(device.id, identity);
      }
    } catch (_) {
      await session.close();
      rethrow;
    }
    _pairingSession = session;
    _pairingDevice = device;

    return DriverPairingSession(
      deviceId: device.id,
      sessionId: session.sessionId,
      pin: null,
      isPaired: false,
      createdAt: DateTime.now(),
      expiresAt: DateTime.now().add(AndroidTvConstants.pairingUserTimeout),
    );
  }

  /// Submit the code shown on the TV to complete pairing.
  ///
  /// On success the TV certificate is persisted against the device and the
  /// pairing socket is closed. On failure the session is dead — the TV answers
  /// once with a bad status and then stays silent on that socket — so it is
  /// dropped and the caller must start over.
  Future<bool> submitPin(DriverPairingSession session, String pin) async {
    if (_disposed) throw StateError('Connection manager disposed');
    final pairing = _pairingSession;
    final device = _pairingDevice;
    if (pairing == null || device == null) {
      throw const DriverPairingException(
        'No pairing session in progress; start pairing again',
      );
    }

    try {
      await pairing.submitCode(pin);
    } catch (_) {
      await _closePairingSession();
      rethrow;
    }

    final serverDer = pairing.serverCertificateDer;
    if (serverDer == null) {
      await _closePairingSession();
      throw const DriverPairingException(
        'Paired, but the TV certificate was not captured; start over',
      );
    }
    await _certificates.savePairedDevice(
      deviceId: device.id,
      host: device.ipAddress,
      serverCertificatePem: certificatePemFromDer(serverDer),
    );
    await _closePairingSession();
    return true;
  }

  /// Disconnect from the device, cancelling any attempt in flight. A pairing
  /// session stays: the user may be pairing another TV meanwhile.
  Future<void> disconnect() async {
    AppLogger.d('[AndroidTvConnMgr] disconnect()');
    _cancelAttempt();
    _emit(TvConnectionState.disconnecting);
    final session = _remote;
    _clearRemote();
    try {
      await session?.close();
    } on DriverException catch (e, s) {
      AppLogger.e('[AndroidTvConnMgr] disconnect error', e, s);
    }
    _emit(TvConnectionState.disconnected);
  }

  /// Send one key press to the connected TV.
  ///
  /// [action] is kept for the [TvDriver] signature; the protocol only models a
  /// single tap (`direction = SHORT`), so it is ignored.
  Future<void> sendKeyEvent(int keyCode, {int action = 0}) async {
    final remote = _remote;
    if (remote == null || !isConnected) {
      throw DriverConnectionException('Not connected to device');
    }
    await remote.sendKeyCode(keyCode);
  }

  /// Send one key press, by logical command.
  Future<void> sendKey(RemoteCommand command) async {
    final remote = _remote;
    if (remote == null || !isConnected) {
      throw DriverConnectionException('Not connected to device');
    }
    await remote.sendKey(command);
  }

  /// Clean up.
  Future<void> dispose() async {
    _disposed = true;
    await _closePairingSession();
    await disconnect();
    await _connectionStateController.close();
  }

  Future<void> _closePairingSession() async {
    final session = _pairingSession;
    _pairingSession = null;
    _pairingDevice = null;
    await session?.close();
  }

  /// Pairing again must not give the saved TV's id to whichever TV now has its
  /// address.
  void _refuseAnotherTv(String deviceId, Uint8List? presentedDer) {
    final saved = _certificates.loadServerCertificate(deviceId);
    if (saved == null || presentedDer == null) return;
    final savedMac = macFromCertificatePem(saved);
    final mac = macFromCertificatePem(certificatePemFromDer(presentedDer));
    if (savedMac == null || mac == null || savedMac == mac) return;
    throw const DriverPairingException(
      'Alamat ini sekarang dipakai TV lain. Pilih TV lewat "Ganti TV".',
    );
  }
}

/// One connect() in flight.
class _Attempt {
  _Attempt(this.target);

  final (String, String, int) target;
  late final Future<DriverConnection> future;
  AndroidTvRemoteSession? session;
  bool cancelled = false;

  void throwIfCancelled() {
    if (cancelled) {
      throw const DriverConnectionException('Connect attempt cancelled');
    }
  }
}
