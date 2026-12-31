import 'package:injectable/injectable.dart';

import '../domain/repositories/remote_repository.dart';
import '../domain/use_cases/forget_tv.dart';
import '../presentation/bloc/auto_connect_engine.dart';
import '../presentation/bloc/remote_bloc.dart';

/// Builds [RemoteBloc] with the forget action as a callback.
///
/// `RemoteBloc` takes a function rather than the [ForgetTv] object so it can be
/// constructed in widget tests without Hive or secure storage.
///
/// **Must be a factory, not a singleton.** `BlocProvider` closes the bloc it
/// creates when the remote page is disposed; handing out a cached instance would
/// mean the next visit gets a closed bloc and every `add()` throws
/// "Cannot add new event after close".
@module
abstract class RemoteBlocModule {
  @injectable
  RemoteBloc remoteBloc(
    AutoConnectEngine engine,
    RemoteRepository repository,
    ForgetTv forgetTv,
  ) => RemoteBloc(engine, repository, (deviceId) => forgetTv(deviceId));
}
