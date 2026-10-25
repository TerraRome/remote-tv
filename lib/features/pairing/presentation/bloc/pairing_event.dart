import '../../../discovery/domain/entities/tv_device.dart';

sealed class PairingEvent {
  const PairingEvent();
}

final class InitiatePairing extends PairingEvent {
  final TvDevice device;
  const InitiatePairing(this.device);
}

final class EnterPin extends PairingEvent {
  final String pin;
  const EnterPin(this.pin);
}

final class ConfirmPin extends PairingEvent {
  final String pin;
  const ConfirmPin(this.pin);
}

final class CancelPairing extends PairingEvent {
  const CancelPairing();
}

final class DisconnectDevice extends PairingEvent {
  final String deviceId;
  const DisconnectDevice(this.deviceId);
}
