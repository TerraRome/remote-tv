import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';

import '../../../../core/discovery/providers/manual/manual_discovery_provider.dart';
import '../../data/mappers/driver_device_mapper.dart';
import '../../domain/entities/tv_device.dart';
import '../../domain/use_cases/watch_discovered_tvs.dart';
import 'discovery_event.dart';
import 'discovery_state.dart';

@injectable
final class DiscoveryBloc extends Bloc<DiscoveryEvent, DiscoveryState> {
  final WatchDiscoveredTvs _watchDiscoveredTvs;
  final ManualDiscoveryProvider _manualDiscovery;
  final DriverDeviceMapper _mapper;
  List<TvDevice> _devices = [];

  DiscoveryBloc(this._watchDiscoveredTvs, this._manualDiscovery, this._mapper)
    : super(const DiscoveryInitial()) {
    on<StartDiscovery>(_onStartDiscovery);
    on<StopDiscovery>(_onStopDiscovery);
    on<RetryDiscovery>(_onRetryDiscovery);
    on<DeviceSelected>(_onDeviceSelected);
  }

  /// Resolves a user-typed IPv4 address into a device, or null when invalid.
  ///
  /// Kept out of the state machine: the page navigates straight to pairing, so
  /// there is no list to update.
  TvDevice? resolveManualIp(String ip) {
    final device = _manualDiscovery.deviceForIp(ip);
    return device == null ? null : _mapper.mapToTvDevice(device);
  }

  Future<void> _onStartDiscovery(
    StartDiscovery event,
    Emitter<DiscoveryState> emit,
  ) async {
    _watchDiscoveredTvs.stop();
    _devices = [];
    emit(const DiscoveryLoading());

    try {
      await emit.forEach<TvDevice>(
        _watchDiscoveredTvs().timeout(
          const Duration(seconds: 12),
          onTimeout: (sink) => sink.close(),
        ),
        onData: (device) {
          _devices.add(device);
          return DiscoveryLoaded(List.unmodifiable(_devices));
        },
        onError: (error, _) => DiscoveryError(error.toString()),
      );
    } catch (e) {
      if (!isClosed) emit(DiscoveryError('Discovery failed: $e'));
      return;
    }

    if (_devices.isEmpty && !isClosed) {
      emit(const DiscoveryEmpty());
    }
  }

  Future<void> _onStopDiscovery(
    StopDiscovery event,
    Emitter<DiscoveryState> emit,
  ) async {
    _watchDiscoveredTvs.stop();
    if (_devices.isEmpty) {
      emit(const DiscoveryEmpty());
    } else {
      emit(DiscoveryLoaded(List.unmodifiable(_devices)));
    }
  }

  Future<void> _onRetryDiscovery(
    RetryDiscovery event,
    Emitter<DiscoveryState> emit,
  ) async {
    _watchDiscoveredTvs.stop();
    _devices = [];
    add(const StartDiscovery());
  }

  void _onDeviceSelected(DeviceSelected event, Emitter<DiscoveryState> emit) {}

  @override
  Future<void> close() {
    _watchDiscoveredTvs.stop();
    return super.close();
  }
}
