// dart format width=80
// GENERATED CODE - DO NOT MODIFY BY HAND

// **************************************************************************
// InjectableConfigGenerator
// **************************************************************************

// ignore_for_file: type=lint
// coverage:ignore-file

// ignore_for_file: no_leading_underscores_for_library_prefixes
import 'package:flutter_secure_storage/flutter_secure_storage.dart' as _i558;
import 'package:get_it/get_it.dart' as _i174;
import 'package:injectable/injectable.dart' as _i526;

import '../core/discovery/di/discovery_module.dart' as _i561;
import '../core/discovery/discovery_provider.dart' as _i221;
import '../core/discovery/discovery_registry.dart' as _i498;
import '../core/discovery/discovery_service.dart' as _i418;
import '../core/discovery/providers/manual/manual_discovery_provider.dart'
    as _i60;
import '../core/drivers/android_tv/android_tv_connection_manager.dart' as _i145;
import '../core/drivers/android_tv/android_tv_driver.dart' as _i842;
import '../core/drivers/android_tv/pairing/certificate_manager.dart' as _i881;
import '../core/drivers/android_tv/protocol/android_tv_message_codec.dart'
    as _i12;
import '../core/drivers/android_tv/transport/tv_mac_probe.dart' as _i700;
import '../core/drivers/di/drivers_module.dart' as _i562;
import '../core/drivers/driver_registry.dart' as _i605;
import '../core/storage/storage_module.dart' as _i624;
import '../core/storage/storage_service.dart' as _i468;
import '../features/discovery/data/datasources/discovery_datasource.dart'
    as _i567;
import '../features/discovery/data/mappers/driver_device_mapper.dart' as _i920;
import '../features/discovery/data/repositories/discovery_repository_impl.dart'
    as _i1056;
import '../features/discovery/domain/repositories/discovery_repository.dart'
    as _i742;
import '../features/discovery/domain/use_cases/discover_tvs.dart' as _i331;
import '../features/discovery/domain/use_cases/watch_discovered_tvs.dart'
    as _i637;
import '../features/discovery/presentation/bloc/discovery_bloc.dart' as _i819;
import '../features/pairing/data/datasources/pairing_datasource.dart' as _i635;
import '../features/pairing/data/repositories/connection_repository_impl.dart'
    as _i726;
import '../features/pairing/domain/repositories/connection_repository.dart'
    as _i194;
import '../features/pairing/presentation/bloc/pairing_bloc.dart' as _i679;
import '../features/remote/data/auto_connect_gateways.dart' as _i360;
import '../features/remote/data/datasources/remote_datasource.dart' as _i223;
import '../features/remote/data/known_tv_resolver.dart' as _i1036;
import '../features/remote/data/repositories/remote_repository_impl.dart'
    as _i386;
import '../features/remote/data/saved_tv_migration.dart' as _i1021;
import '../features/remote/data/saved_tv_store.dart' as _i142;
import '../features/remote/di/auto_connect_module.dart' as _i376;
import '../features/remote/di/remote_bloc_module.dart' as _i462;
import '../features/remote/domain/repositories/remote_repository.dart' as _i718;
import '../features/remote/domain/repositories/saved_tv_gateway.dart' as _i80;
import '../features/remote/domain/use_cases/forget_tv.dart' as _i1057;
import '../features/remote/presentation/bloc/auto_connect_engine.dart' as _i511;
import '../features/remote/presentation/bloc/remote_bloc.dart' as _i976;

extension GetItInjectableX on _i174.GetIt {
  // initializes the registration of main-scope dependencies inside of GetIt
  _i174.GetIt init({
    String? environment,
    _i526.EnvironmentFilter? environmentFilter,
  }) {
    final gh = _i526.GetItHelper(this, environment, environmentFilter);
    final discoveryModule = _$DiscoveryModule();
    final storageModule = _$StorageModule();
    final driversModule = _$DriversModule();
    final autoConnectModule = _$AutoConnectModule();
    final remoteBlocModule = _$RemoteBlocModule();
    gh.factory<_i920.DriverDeviceMapper>(() => _i920.DriverDeviceMapper());
    gh.singleton<_i60.ManualDiscoveryProvider>(
      () => discoveryModule.manualDiscoveryProvider,
    );
    gh.singleton<List<_i221.DiscoveryProvider>>(
      () => discoveryModule.providerList,
    );
    gh.singleton<_i498.DiscoveryRegistry>(
      () => discoveryModule.discoveryRegistry,
    );
    gh.singleton<_i418.DiscoveryService>(
      () => discoveryModule.discoveryService,
    );
    gh.singleton<_i12.AndroidTvMessageCodec>(
      () => _i12.AndroidTvMessageCodec(),
    );
    gh.singleton<_i468.StorageService>(() => _i468.StorageService());
    gh.lazySingleton<_i700.TvMacProbe>(() => _i700.TvMacProbe());
    gh.lazySingleton<_i558.FlutterSecureStorage>(
      () => storageModule.secureStorage(),
    );
    gh.singleton<_i221.DiscoveryProvider>(
      () => discoveryModule.mdnsProvider,
      instanceName: 'mdns',
    );
    gh.singleton<_i221.DiscoveryProvider>(
      () => discoveryModule.manualProvider,
      instanceName: 'manual',
    );
    gh.factory<_i567.DiscoveryDatasource>(
      () => _i567.DiscoveryDatasourceImpl(gh<_i418.DiscoveryService>()),
    );
    gh.singleton<_i881.CertificateManager>(
      () => _i881.CertificateManager(
        storage: gh<_i468.StorageService>(),
        secureStorage: gh<_i558.FlutterSecureStorage>(),
      ),
    );
    gh.singleton<_i142.SavedTvStore>(
      () => _i142.SavedTvStore(storage: gh<_i468.StorageService>()),
    );
    gh.lazySingleton<_i1057.ForgetTv>(
      () => _i1057.ForgetTv(
        gh<_i142.SavedTvStore>(),
        gh<_i881.CertificateManager>(),
      ),
    );
    gh.lazySingleton<_i80.SavedTvGateway>(
      () => _i360.HiveSavedTvGateway(gh<_i142.SavedTvStore>()),
    );
    gh.lazySingleton<_i1036.KnownTvResolver>(
      () => _i1036.KnownTvResolver(
        gh<_i142.SavedTvStore>(),
        gh<_i881.CertificateManager>(),
        gh<_i700.TvMacProbe>(),
      ),
    );
    gh.singleton<_i145.AndroidTvConnectionManager>(
      () => _i145.AndroidTvConnectionManager(
        certificates: gh<_i881.CertificateManager>(),
      ),
    );
    gh.singleton<_i842.AndroidTvDriver>(
      () => _i842.AndroidTvDriver(gh<_i145.AndroidTvConnectionManager>()),
      instanceName: 'android_tv',
    );
    gh.lazySingleton<_i1021.SavedTvMigration>(
      () => _i1021.SavedTvMigration(
        gh<_i142.SavedTvStore>(),
        gh<_i468.StorageService>(),
        gh<_i881.CertificateManager>(),
        gh<_i558.FlutterSecureStorage>(),
      ),
    );
    gh.lazySingleton<_i360.AutoConnectConnector>(
      () => _i360.AutoConnectConnector(gh<_i145.AndroidTvConnectionManager>()),
    );
    gh.lazySingleton<_i605.DriverRegistry>(
      () => driversModule.driverRegistry(
        gh<_i842.AndroidTvDriver>(instanceName: 'android_tv'),
      ),
    );
    gh.factory<_i742.DiscoveryRepository>(
      () => _i1056.DiscoveryRepositoryImpl(
        gh<_i567.DiscoveryDatasource>(),
        gh<_i605.DriverRegistry>(),
        gh<_i920.DriverDeviceMapper>(),
      ),
    );
    gh.factory<_i635.PairingDatasource>(
      () => _i635.PairingDatasource(gh<_i605.DriverRegistry>()),
    );
    gh.factory<_i223.RemoteDatasource>(
      () => _i223.RemoteDatasource(gh<_i605.DriverRegistry>()),
    );
    gh.factory<_i194.ConnectionRepository>(
      () => _i726.ConnectionRepositoryImpl(gh<_i635.PairingDatasource>()),
    );
    gh.lazySingleton<_i718.RemoteRepository>(
      () => _i386.RemoteRepositoryImpl(gh<_i223.RemoteDatasource>()),
    );
    gh.factory<_i331.DiscoverTvs>(
      () => _i331.DiscoverTvs(gh<_i742.DiscoveryRepository>()),
    );
    gh.factory<_i637.WatchDiscoveredTvs>(
      () => _i637.WatchDiscoveredTvs(gh<_i742.DiscoveryRepository>()),
    );
    gh.lazySingleton<_i360.MdnsHostResolver>(
      () => _i360.MdnsHostResolver(
        gh<_i637.WatchDiscoveredTvs>(),
        gh<_i1036.KnownTvResolver>(),
      ),
    );
    gh.lazySingleton<_i511.AutoConnectEngine>(
      () => autoConnectModule.autoConnectEngine(
        gh<_i80.SavedTvGateway>(),
        gh<_i360.AutoConnectConnector>(),
        gh<_i360.MdnsHostResolver>(),
      ),
    );
    gh.factory<_i819.DiscoveryBloc>(
      () => _i819.DiscoveryBloc(
        gh<_i637.WatchDiscoveredTvs>(),
        gh<_i60.ManualDiscoveryProvider>(),
        gh<_i920.DriverDeviceMapper>(),
        gh<_i1036.KnownTvResolver>(),
        gh<_i142.SavedTvStore>(),
        gh<_i511.AutoConnectEngine>(),
      ),
    );
    gh.factory<_i679.PairingBloc>(
      () => _i679.PairingBloc(
        gh<_i194.ConnectionRepository>(),
        gh<_i142.SavedTvStore>(),
        gh<_i511.AutoConnectEngine>(),
      ),
    );
    gh.factory<_i976.RemoteBloc>(
      () => remoteBlocModule.remoteBloc(
        gh<_i511.AutoConnectEngine>(),
        gh<_i718.RemoteRepository>(),
        gh<_i1057.ForgetTv>(),
      ),
    );
    return this;
  }
}

class _$DiscoveryModule extends _i561.DiscoveryModule {}

class _$StorageModule extends _i624.StorageModule {}

class _$DriversModule extends _i562.DriversModule {}

class _$AutoConnectModule extends _i376.AutoConnectModule {}

class _$RemoteBlocModule extends _i462.RemoteBlocModule {}
