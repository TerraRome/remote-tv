import 'package:injectable/injectable.dart';

import '../data/auto_connect_gateways.dart';
import '../domain/repositories/saved_tv_gateway.dart';
import '../presentation/bloc/auto_connect_engine.dart';

/// Wires [AutoConnectEngine] from its three collaborators.
///
/// The engine itself is a plain class (no annotations) so it stays constructible
/// in tests without a container.
@module
abstract class AutoConnectModule {
  @lazySingleton
  AutoConnectEngine autoConnectEngine(
    // Take the interface: HiveSavedTvGateway is registered *as* SavedTvGateway,
    // so asking for the concrete class would fail to resolve at runtime.
    SavedTvGateway gateway,
    AutoConnectConnector connector,
    MdnsHostResolver resolver,
  ) => AutoConnectEngine(
    gateway: gateway,
    link: connector,
    resolver: resolver.resolve,
  );
}
