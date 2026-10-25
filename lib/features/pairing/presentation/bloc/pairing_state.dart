import '../../../discovery/domain/entities/tv_device.dart';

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
  final int pin;
  const PairingAwaitingPin({
    required this.device,
    required this.sessionId,
    required this.pin,
  });
}

final class PairingSuccess extends PairingState {
  final TvDevice device;
  const PairingSuccess(this.device);
}

final class PairingError extends PairingState {
  final String message;
  const PairingError(this.message);
}
