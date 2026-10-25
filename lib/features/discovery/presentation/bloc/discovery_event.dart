import '../../domain/entities/tv_device.dart';

sealed class DiscoveryEvent {
  const DiscoveryEvent();
}

final class StartDiscovery extends DiscoveryEvent {
  const StartDiscovery();
}

final class StopDiscovery extends DiscoveryEvent {
  const StopDiscovery();
}

final class RetryDiscovery extends DiscoveryEvent {
  const RetryDiscovery();
}

final class DeviceSelected extends DiscoveryEvent {
  final TvDevice device;
  const DeviceSelected(this.device);
}
