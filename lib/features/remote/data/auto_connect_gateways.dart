import 'package:injectable/injectable.dart';

import '../../../../core/drivers/android_tv/android_tv_connection_manager.dart';
import '../../../../core/drivers/models/driver_device.dart' as drv;
import '../../../../core/logger/app_logger.dart';
import '../../discovery/domain/use_cases/watch_discovered_tvs.dart';
import '../domain/entities/saved_tv.dart';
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
  Future<void> writeHost(String deviceId, String host) async {
    final current = _store.read();
    if (current == null || current.id != deviceId) return;
    await _store.write(current.copyWith(host: host));
  }
}

/// Opens the remote connection for the auto-connect engine.
///
/// Lives in the data layer so the engine can stay Flutter-free.
@LazySingleton()
final class AutoConnectConnector {
  AutoConnectConnector(this._connectionManager, this._store);

  final AndroidTvConnectionManager _connectionManager;
  final SavedTvStore _store;

  /// Connects to [host] for the remembered TV.
  Future<void> connect(String host) async {
    final saved = _store.read();
    if (saved == null) {
      throw StateError('AutoConnectConnector used without a saved TV');
    }
    final device = drv.DriverDevice(
      id: saved.id,
      name: saved.name,
      ipAddress: host,
      port: saved.port,
      deviceType: 'android_tv',
    );
    AppLogger.d('[auto] connecting to $host for ${saved.id}');
    await _connectionManager.connect(device);
    await _store.write(saved.copyWith(lastConnectedAt: DateTime.now()));
  }
}

/// Resolves a device id to a fresh address with a short mDNS scan.
@LazySingleton()
final class MdnsHostResolver {
  MdnsHostResolver(this._watch);

  final WatchDiscoveredTvs _watch;

  /// Scan for at most 8 s and return the address of [deviceId], if advertised.
  Future<String?> resolve(String deviceId) async {
    AppLogger.d('[auto] scanning for $deviceId');
    try {
      await for (final device in _watch().timeout(
        const Duration(seconds: 8),
        onTimeout: (sink) => sink.close(),
      )) {
        if (device.id == deviceId) {
          AppLogger.i('[auto] found $deviceId at ${device.ipAddress}');
          return device.ipAddress;
        }
      }
    } catch (error, stackTrace) {
      AppLogger.w('[auto] scan failed', error, stackTrace);
    }
    return null;
  }
}
