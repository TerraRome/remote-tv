import '../../../../core/enums/remote_command.dart';
import 'auto_connect_state.dart';

sealed class RemoteEvent {
  const RemoteEvent();
}

final class RemoteCommandIssued extends RemoteEvent {
  final RemoteCommand command;
  const RemoteCommandIssued(this.command);
}

/// The engine moved; the bloc adds this to itself.
final class RemoteConnectionChanged extends RemoteEvent {
  final AutoConnectState connection;
  const RemoteConnectionChanged(this.connection);
}
