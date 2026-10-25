import 'package:injectable/injectable.dart';

import '../domain/repositories/remote_repository.dart';
import '../domain/use_cases/forget_tv.dart';
import '../presentation/bloc/remote_bloc.dart';

/// Builds [RemoteBloc] with the forget action as a callback.
///
/// `RemoteBloc` takes a function rather than the [ForgetTv] object so it can be
/// constructed in widget tests without Hive or secure storage.
@module
abstract class RemoteBlocModule {
  @lazySingleton
  RemoteBloc remoteBloc(RemoteRepository repository, ForgetTv forgetTv) =>
      RemoteBloc(repository, (deviceId) => forgetTv(deviceId));
}
