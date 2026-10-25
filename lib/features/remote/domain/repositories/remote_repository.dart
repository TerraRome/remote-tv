import '../../../../core/enums/remote_command.dart';
import '../../../discovery/domain/entities/tv_device.dart';

abstract interface class RemoteRepository {
  Future<void> sendCommand(TvDevice device, RemoteCommand command);
}
