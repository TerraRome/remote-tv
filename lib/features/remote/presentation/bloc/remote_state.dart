import '../../../discovery/domain/entities/tv_device.dart';

/// Explicit connection status the remote UI renders.
///
/// The UI only reads this; it never guesses from side effects.
enum RemoteConnectionStatus {
  disconnected,
  connecting,
  ready,
  reconnecting,
  failed,
  pairingRequired,
}

sealed class RemoteState {
  const RemoteState();

  RemoteConnectionStatus get status;
  TvDevice get device;
}

final class RemoteInitial extends RemoteState {
  @override
  final TvDevice device;
  const RemoteInitial(this.device);

  @override
  RemoteConnectionStatus get status => RemoteConnectionStatus.disconnected;
}

final class RemoteConnecting extends RemoteState {
  @override
  final TvDevice device;
  const RemoteConnecting(this.device);

  @override
  RemoteConnectionStatus get status => RemoteConnectionStatus.connecting;
}

final class RemoteReady extends RemoteState {
  @override
  final TvDevice device;
  const RemoteReady(this.device);

  @override
  RemoteConnectionStatus get status => RemoteConnectionStatus.ready;
}

final class RemoteReconnecting extends RemoteState {
  @override
  final TvDevice device;
  final int attempt;
  final int maxAttempts;
  const RemoteReconnecting(this.device, this.attempt, this.maxAttempts);

  @override
  RemoteConnectionStatus get status => RemoteConnectionStatus.reconnecting;
}

final class RemoteFailed extends RemoteState {
  @override
  final TvDevice device;
  final String reason;
  const RemoteFailed(this.device, this.reason);

  @override
  RemoteConnectionStatus get status => RemoteConnectionStatus.failed;
}

final class RemotePairingRequired extends RemoteState {
  @override
  final TvDevice device;
  final String reason;
  const RemotePairingRequired(this.device, this.reason);

  @override
  RemoteConnectionStatus get status => RemoteConnectionStatus.pairingRequired;
}

/// Transient message for the snackbar (a key press that could not be sent).
final class RemoteCommandRejected extends RemoteState {
  final RemoteState previous;
  final String message;
  const RemoteCommandRejected(this.previous, this.message);

  @override
  RemoteConnectionStatus get status => previous.status;

  @override
  TvDevice get device => previous.device;
}
