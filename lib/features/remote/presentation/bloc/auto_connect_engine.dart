import 'dart:async';

import '../../../../core/drivers/driver_exception.dart';
import '../../../../core/logger/app_logger.dart';
import '../../domain/entities/saved_tv.dart';
import 'auto_connect_state.dart';

/// Opens a remote connection to [host]. Throws [DriverPairingRequiredException]
/// when the TV rejects our certificate.
typedef RemoteConnector = Future<void> Function(String host);

/// Short mDNS scan; returns the new host for [deviceId], or null when the TV is
/// not advertising.
typedef HostResolver = Future<String?> Function(String deviceId);

/// Reads and updates the remembered TV.
abstract interface class SavedTvGateway {
  SavedTv? read();
  Future<void> writeHost(String deviceId, String host);
}

/// Drives the "open the app and it just connects" flow.
///
/// Deliberately free of Flutter and Hive so the whole decision tree — stored
/// address, DHCP change, rejection, backoff — can be unit tested with fakes.
///
/// Order of operations for [start]:
///  1. no saved TV -> [AutoConnectNoSavedTv];
///  2. try the stored host;
///  3. on failure, one mDNS scan matched by device id, then retry once;
///  4. still failing -> [AutoConnectFailed] with `tvNotFound: true`.
///
/// [reconnectAfterDrop] retries with a bounded backoff (1s, 2s, 4s) and never
/// runs forever.
final class AutoConnectEngine {
  AutoConnectEngine({
    required SavedTvGateway gateway,
    required RemoteConnector connector,
    required HostResolver resolver,
    this.backoff = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
    ],
  }) : _gateway = gateway,
       _connector = connector,
       _resolver = resolver;

  final SavedTvGateway _gateway;
  final RemoteConnector _connector;
  final HostResolver _resolver;

  /// Delays between reconnect attempts. Its length is the attempt budget.
  final List<Duration> backoff;

  int get maxAttempts => backoff.length;

  final _states = StreamController<AutoConnectState>.broadcast();

  AutoConnectState _state = const AutoConnectState.noSavedTv();
  AutoConnectState get state => _state;

  /// Emits every state change. The bloc mirrors this into the UI.
  Stream<AutoConnectState> get states => _states.stream;

  /// Set while the app is backgrounded: no reconnect loops may run.
  bool _suspended = false;

  void _emit(AutoConnectState next) {
    _state = next;
    if (!_states.isClosed) _states.add(next);
  }

  /// Called once at startup.
  Future<void> start() async {
    final saved = _gateway.read();
    if (saved == null || !saved.paired) {
      AppLogger.d('[auto] no saved TV');
      _emit(const AutoConnectState.noSavedTv());
      return;
    }
    AppLogger.i('[auto] saved TV ${saved.id} (${saved.name}) at ${saved.host}');
    await _connectInitial(saved);
  }

  Future<void> _connectInitial(SavedTv saved) async {
    _emit(AutoConnectState.connecting(tvName: saved.name));

    try {
      await _connector(saved.host);
      _emit(
        AutoConnectState.ready(
          tvId: saved.id,
          tvName: saved.name,
          host: saved.host,
          port: saved.port,
        ),
      );
      return;
    } on DriverPairingRequiredException catch (error) {
      // Identity rejected: retrying or rescanning cannot help.
      AppLogger.w('[auto] TV rejected our certificate', error);
      _emit(
        AutoConnectState.pairingRequired(
          tvId: saved.id,
          tvName: saved.name,
          reason: error.message,
        ),
      );
      return;
    } catch (error, stackTrace) {
      AppLogger.w('[auto] stored host ${saved.host} failed', error, stackTrace);
    }

    // The address may be stale (DHCP). One scan, matched by stable id.
    _emit(AutoConnectState.rediscovering(tvName: saved.name));
    final String? newHost;
    try {
      newHost = await _resolver(saved.id);
    } on Object catch (error, stackTrace) {
      AppLogger.w('[auto] rediscovery failed', error, stackTrace);
      _emit(
        AutoConnectState.failed(
          reason: 'Pencarian TV gagal: $error',
          tvNotFound: true,
        ),
      );
      return;
    }

    if (newHost == null) {
      AppLogger.w('[auto] TV ${saved.id} not found on the network');
      _emit(
        const AutoConnectState.failed(
          reason: 'TV tidak ditemukan di jaringan',
          tvNotFound: true,
        ),
      );
      return;
    }

    if (newHost != saved.host) {
      AppLogger.i('[auto] address changed ${saved.host} -> $newHost');
      await _gateway.writeHost(saved.id, newHost);
    }

    try {
      await _connector(newHost);
      _emit(
        AutoConnectState.ready(
          tvId: saved.id,
          tvName: saved.name,
          host: newHost,
          port: saved.port,
        ),
      );
    } on DriverPairingRequiredException catch (error) {
      _emit(
        AutoConnectState.pairingRequired(
          tvId: saved.id,
          tvName: saved.name,
          reason: error.message,
        ),
      );
    } catch (error, stackTrace) {
      AppLogger.w('[auto] reconnect at $newHost failed', error, stackTrace);
      _emit(
        AutoConnectState.failed(
          reason: 'Gagal menyambung ke ${saved.name}: $error',
          tvNotFound: false,
        ),
      );
    }
  }

  /// Called when the app resumes or the network changes.
  ///
  /// No-op unless there is a saved TV and the current state is not already
  /// ready or suspended.
  Future<void> onResumed() async {
    _suspended = false;
    final saved = _gateway.read();
    if (saved == null || !saved.paired) return;
    if (_state is AutoConnectReady) return;
    if (_state is AutoConnectPairingRequired) return;
    await _connectInitial(saved);
  }

  /// Stop any reconnect work. Called when the app goes to the background.
  void suspend() {
    _suspended = true;
  }

  /// Bounded retry loop used after a live connection drops.
  ///
  /// Returns true when a connection was re-established. Never loops forever:
  /// after the last backoff delay the state becomes [AutoConnectFailed].
  Future<bool> reconnectAfterDrop() async {
    final saved = _gateway.read();
    if (saved == null || !saved.paired) return false;
    if (_suspended) {
      AppLogger.d('[auto] reconnect skipped: app is in the background');
      return false;
    }

    for (var attempt = 0; attempt < backoff.length; attempt++) {
      if (_suspended) return false;
      _emit(
        AutoConnectState.reconnecting(
          tvName: saved.name,
          attempt: attempt + 1,
          maxAttempts: backoff.length,
        ),
      );
      await Future<void>.delayed(backoff[attempt]);
      if (_suspended) return false;

      try {
        await _connector(saved.host);
        _emit(
          AutoConnectState.ready(
            tvId: saved.id,
            tvName: saved.name,
            host: saved.host,
            port: saved.port,
          ),
        );
        return true;
      } on DriverPairingRequiredException catch (error) {
        _emit(
          AutoConnectState.pairingRequired(
            tvId: saved.id,
            tvName: saved.name,
            reason: error.message,
          ),
        );
        return false;
      } catch (error, stackTrace) {
        AppLogger.w('[auto] attempt ${attempt + 1} failed', error, stackTrace);
      }
    }

    _emit(
      AutoConnectState.failed(
        reason: 'Tidak bisa menyambung ulang ke ${saved.name}',
        tvNotFound: false,
      ),
    );
    return false;
  }

  Future<void> dispose() => _states.close();
}
