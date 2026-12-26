import '../../domain/entities/tv_device.dart';

sealed class DiscoveryState {
  const DiscoveryState();
}

final class DiscoveryInitial extends DiscoveryState {
  const DiscoveryInitial();
}

final class DiscoveryLoading extends DiscoveryState {
  const DiscoveryLoading();
}

final class DiscoveryEmpty extends DiscoveryState {
  const DiscoveryEmpty();
}

final class DiscoveryLoaded extends DiscoveryState {
  final List<TvDevice> devices;
  final bool scanning;
  const DiscoveryLoaded(this.devices, {this.scanning = false});
}

final class DiscoveryError extends DiscoveryState {
  final String message;
  const DiscoveryError(this.message);
}
