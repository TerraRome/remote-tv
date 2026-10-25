import '../../../../core/enums/remote_command.dart';
import '../../../discovery/domain/entities/tv_device.dart';

sealed class RemoteEvent {
  const RemoteEvent();
}

final class RemoteCommandIssued extends RemoteEvent {
  final RemoteCommand command;
  const RemoteCommandIssued(this.command);
}

final class RemoteDeviceChanged extends RemoteEvent {
  final TvDevice device;
  const RemoteDeviceChanged(this.device);
}
