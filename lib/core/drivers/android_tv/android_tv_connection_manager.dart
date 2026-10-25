import 'dart:async';

import 'package:injectable/injectable.dart';

import '../../constants/android_tv_constants.dart';
import '../../enums/connection_state.dart';
import '../../enums/remote_command.dart';
import '../../logger/app_logger.dart';
import '../driver_exception.dart';
import '../models/driver_connection.dart';
import '../models/driver_device.dart';
import '../models/driver_pairing_session.dart';
import 'pairing/android_tv_pairing_session.dart';
import 'pairing/certificate_manager.dart';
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
  AndroidTvPairingSession? _pairingSession;
  DriverDevice? _pairingDevice;

  DriverDevice? _connectedDevice;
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
  /// stored at pairing time.
  ///
  /// Reconnects only: pairing is never attempted here. If the TV rejects our
  /// client certificate, [DriverPairingRequiredException] is thrown and the
  /// caller must run the pairing flow.
  Future<DriverConnection> connect(
    DriverDevice device, {
    int maxRetries = 3,
    Duration retryDelay = const Duration(seconds: 2),
  }) async {
    AppLogger.d(
      '[AndroidTvConnMgr] connect() ${device.ipAddress}:${device.port}',
    );
    if (_disposed) throw StateError('Connection manager disposed');

    final port = device.port == 0 ? AndroidTvConstants.remotePort : device.port;

    if (isConnected) {
      if (_connectedDevice?.ipAddress == device.ipAddress &&
          _connectedDevice?.port == port) {
        AppLogger.d('[AndroidTvConnMgr] already connected to same device');
        return _connectionFor(device);
      }
      AppLogger.d('[AndroidTvConnMgr] different device, disconnecting first');
      await disconnect();
    }

    // A stored server certificate is what makes this a reconnect. Without it we
    // have no proof this device was ever paired, so say so instead of silently
    // doing a full pairing handshake.
    if (!_certificates.isPaired(device.id) ||
        _certificates.loadServerCertificate(device.id) == null) {
      throw DriverPairingRequiredException(
        'Device ${device.id} has no stored certificate; pair it first',
      );
    }

    _connectionStateController.add(TvConnectionState.connecting);

    for (int attempt = 0; attempt <= maxRetries; attempt++) {
      AppLogger.d('[AndroidTvConnMgr] connect attempt $attempt/$maxRetries');
      try {
        final session = await _newRemoteSession(device);
        await session.start(host: device.ipAddress, port: port);
        _remote = session;
        _connectedDevice = device;
        _connectedAt = DateTime.now();
        _connectionStateController.add(TvConnectionState.connected);
        AppLogger.i(
          '[AndroidTvConnMgr] connected to ${device.ipAddress}:$port',
        );
        return _connectionFor(device);
      } on DriverPairingRequiredException {
        // Never retried: the identity is wrong, retrying cannot help.
        _connectionStateController.add(TvConnectionState.failed);
        rethrow;
      } on DriverException catch (e, s) {
        AppLogger.w(
          '[AndroidTvConnMgr] DriverException attempt $attempt',
          e,
          s,
        );
        if (attempt >= maxRetries) {
          _connectionStateController.add(TvConnectionState.failed);
          rethrow;
        }
        await Future<void>.delayed(retryDelay);
      } catch (e, s) {
        AppLogger.e('[AndroidTvConnMgr] error attempt $attempt', e, s);
        if (attempt >= maxRetries) {
          _connectionStateController.add(TvConnectionState.failed);
          throw DriverConnectionException(
            'Failed to connect to ${device.ipAddress}:$port after '
            '${maxRetries + 1} attempts: $e',
            cause: e is Exception ? e : null,
          );
        }
        await Future<void>.delayed(retryDelay);
      }
    }
    throw DriverConnectionException('Unreachable');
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
    final transport = await _newTransport(device);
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

  /// Disconnect from the device.
  Future<void> disconnect() async {
    AppLogger.d('[AndroidTvConnMgr] disconnect()');
    _connectionStateController.add(TvConnectionState.disconnecting);
    // An in-flight pairing session holds its own socket; drop it too.
    await _closePairingSession();
    try {
      await _remote?.close();
    } on DriverException catch (e, s) {
      AppLogger.e('[AndroidTvConnMgr] disconnect error', e, s);
    }
    _remote = null;
    _connectedDevice = null;
    _connectedAt = null;
    _connectionStateController.add(TvConnectionState.disconnected);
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

  /// Build a transport carrying this device's client certificate.
  Future<SecureTlsTransport> _newTransport(DriverDevice device) async {
    final certificatePem = await _certificates.ensureCertificate(
      device.id,
      commonName: AndroidTvConstants.clientName,
    );
    final privateKeyPem = await _certificates.loadPrivateKey(device.id);
    return SecureTlsTransport(
      clientCertificatePem: certificatePem,
      privateKeyPem: privateKeyPem,
    );
  }

  Future<AndroidTvRemoteSession> _newRemoteSession(DriverDevice device) async {
    return AndroidTvRemoteSession(
      transport: await _newTransport(device),
      stageTimeout: AndroidTvConstants.remoteStageTimeout,
      keepaliveTimeout: AndroidTvConstants.remoteKeepaliveTimeout,
    );
  }
}
