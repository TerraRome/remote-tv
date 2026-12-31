import '../../domain/entities/saved_tv.dart';

/// Explicit connection status the remote UI renders.
///
/// The UI only reads this; it never guesses from side effects.
enum RemoteConnectionStatus { connecting, ready, unreachable, pairingRequired }

sealed class RemoteState {
  const RemoteState();

  RemoteConnectionStatus get status;

  /// Null only when there is no current TV.
  SavedTv? get tv;
}

final class RemoteConnecting extends RemoteState {
  @override
  final SavedTv? tv;
  const RemoteConnecting(this.tv);

  @override
  RemoteConnectionStatus get status => RemoteConnectionStatus.connecting;
}

final class RemoteReady extends RemoteState {
  @override
  final SavedTv tv;
  const RemoteReady(this.tv);

  @override
  RemoteConnectionStatus get status => RemoteConnectionStatus.ready;
}

final class RemoteUnreachable extends RemoteState {
  @override
  final SavedTv tv;
  const RemoteUnreachable(this.tv);

  @override
  RemoteConnectionStatus get status => RemoteConnectionStatus.unreachable;
}

final class RemotePairingRequired extends RemoteState {
  @override
  final SavedTv tv;
  const RemotePairingRequired(this.tv);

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
  SavedTv? get tv => previous.tv;
}
