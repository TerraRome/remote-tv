import '../../../discovery/domain/entities/tv_device.dart';

sealed class RemoteState {
  const RemoteState();
}

final class RemoteInitial extends RemoteState {
  const RemoteInitial();
}

final class RemoteReady extends RemoteState {
  final TvDevice device;
  const RemoteReady(this.device);
}

final class RemoteCommandSent extends RemoteState {
  final String message;
  const RemoteCommandSent(this.message);
}

final class RemoteError extends RemoteState {
  final String message;
  const RemoteError(this.message);
}
