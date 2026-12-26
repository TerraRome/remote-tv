import '../../../discovery/domain/entities/tv_device.dart';
import '../../../remote/domain/entities/saved_tv.dart';

sealed class PairingState {
  const PairingState();
}

final class PairingIdle extends PairingState {
  const PairingIdle();
}

final class PairingInProgress extends PairingState {
  final TvDevice device;
  const PairingInProgress(this.device);
}

final class PairingAwaitingPin extends PairingState {
  final TvDevice device;
  final String sessionId;
  final String? pin;

  /// When the pairing session dies (idle timeout). Null when the driver does
  /// not report one; the UI then assumes the 60s default.
  final DateTime? expiresAt;

  const PairingAwaitingPin({
    required this.device,
    required this.sessionId,
    this.pin,
    this.expiresAt,
  });
}

final class PairingVerifying extends PairingState {
  final TvDevice device;
  const PairingVerifying(this.device);
}

final class PairingSuccess extends PairingState {
  final SavedTv tv;
  const PairingSuccess(this.tv);
}

final class PairingError extends PairingState {
  final String message;

  /// True when the TV rejected the code we sent, which means the TV is now
  /// showing a different code and the whole flow must restart.
  final bool codeRejected;

  const PairingError(this.message, {this.codeRejected = false});
}
