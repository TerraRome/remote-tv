import 'dart:async';

import 'package:injectable/injectable.dart';

import '../../../../core/discovery/device_identity.dart';
import '../../../../core/drivers/android_tv/android_tv_connection_manager.dart';
import '../../../../core/drivers/models/driver_device.dart' as drv;
import '../../../../core/enums/connection_state.dart';
import '../../../../core/logger/app_logger.dart';
import '../../discovery/domain/entities/tv_device.dart';
import '../../discovery/domain/use_cases/watch_discovered_tvs.dart';
import '../domain/entities/saved_tv.dart';
import 'known_tv_resolver.dart';
import 'saved_tv_store.dart';
import '../presentation/bloc/auto_connect_engine.dart';

/// Hive-backed [SavedTvGateway] for the auto-connect engine.
@LazySingleton(as: SavedTvGateway)
final class HiveSavedTvGateway implements SavedTvGateway {
  HiveSavedTvGateway(this._store);

  final SavedTvStore _store;

  @override
  SavedTv? read() => _store.read();

  @override
  SavedTv? byId(String id) => _store.byId(id);

  @override
  Future<void> update(SavedTv tv) => _store.update(tv);

  @override
  Future<void> write(SavedTv tv) => _store.write(tv);
}

/// The connection manager as the auto-connect engine sees it.
///
/// Lives in the data layer so the engine can stay Flutter-free.
@LazySingleton()
final class AutoConnectConnector implements RemoteLink {
  AutoConnectConnector(this._connectionManager);

  final AndroidTvConnectionManager _connectionManager;

  @override
  Future<void> connect(SavedTv tv) async {
    AppLogger.d('[auto] connecting to ${tv.host} for ${tv.id}');
    await _connectionManager.connect(
      drv.DriverDevice(
        id: tv.id,
        name: tv.name,
        ipAddress: tv.host,
        port: tv.port,
        deviceType: 'android_tv',
      ),
    );
  }

  @override
  Future<void> disconnect() => _connectionManager.disconnect();

  @override
  Future<void> dropIfStale() => _connectionManager.dropIfStale();

  @override
  bool get isConnected => _connectionManager.isConnected;

  @override
  Stream<void> get drops => _connectionManager.connectionState.where(
    (state) => state == TvConnectionState.disconnected,
  );
}

/// Resolves a device id to a fresh address with a short mDNS scan.
@LazySingleton()
final class MdnsHostResolver {
  MdnsHostResolver(this._watch, this._knownTvs);

  final WatchDiscoveredTvs _watch;
  final KnownTvResolver _knownTvs;

  /// Scan for at most 15 s and return the address of [deviceId], if advertised.
  Future<String?> resolve(String deviceId) async {
    AppLogger.d('[auto] scanning for $deviceId');
    final result = Completer<String?>();
    void finish(String? address) {
      if (!result.isCompleted) result.complete(address);
    }

    Future<void> check(TvDevice device) async {
      var matches = device.id == deviceId;
      // A TV advertised without its MAC is identified by its certificate.
      if (!matches && !isMacBasedId(device.id)) {
        matches = (await _knownTvs.resolve(device)).saved?.id == deviceId;
      }
      if (matches && !result.isCompleted) {
        AppLogger.i('[auto] found $deviceId at ${device.ipAddress}');
        finish(device.ipAddress);
      }
    }

    void failed(Object error, StackTrace stackTrace) =>
        AppLogger.w('[auto] scan failed', error, stackTrace);

    final checks = <Future<void>>[];
    final scan = _watch().listen(
      (device) => checks.add(check(device).catchError(failed)),
      onError: failed,
      onDone: () => Future.wait(checks).then((_) => finish(null)),
    );
    final limit = Timer(const Duration(seconds: 15), () => finish(null));
    try {
      return await result.future;
    } finally {
      limit.cancel();
      // Not stopping the scan: DiscoveryService is shared with the TV list, and
      // the scan ends by itself.
      unawaited(scan.cancel());
    }
  }
}
