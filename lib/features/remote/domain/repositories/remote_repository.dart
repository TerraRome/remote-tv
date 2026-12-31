import '../../../../core/enums/remote_command.dart';

abstract interface class RemoteRepository {
  Future<void> sendCommand(RemoteCommand command);
}
