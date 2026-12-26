import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';

import '../../../../core/discovery/providers/manual/manual_address.dart';
import '../../../../core/discovery/providers/manual/manual_discovery_provider.dart';
import '../../../remote/data/known_tv_resolver.dart';
import '../../../remote/data/saved_tv_store.dart';
import '../../../remote/domain/entities/saved_tv.dart';
import '../../../remote/presentation/bloc/auto_connect_engine.dart';
import '../../data/mappers/driver_device_mapper.dart';
import '../../domain/entities/tv_device.dart';
import '../../domain/use_cases/watch_discovered_tvs.dart';
import 'discovery_event.dart';
import 'discovery_state.dart';

/// A line of the TV list.
typedef TvRow = ({TvDevice device, bool saved});

@injectable
final class DiscoveryBloc extends Bloc<DiscoveryEvent, DiscoveryState> {
  final WatchDiscoveredTvs _watchDiscoveredTvs;
  final ManualDiscoveryProvider _manualDiscovery;
  final DriverDeviceMapper _mapper;
  final KnownTvResolver _knownTvs;
  final SavedTvStore _savedTvs;
  final AutoConnectEngine _engine;
  List<TvDevice> _devices = [];
  int _scan = 0;

  DiscoveryBloc(
    this._watchDiscoveredTvs,
    this._manualDiscovery,
    this._mapper,
    this._knownTvs,
    this._savedTvs,
    this._engine,
  ) : super(const DiscoveryInitial()) {
    on<StartDiscovery>(_onStartDiscovery);
    on<StopDiscovery>(_onStopDiscovery);
    on<RetryDiscovery>(_onRetryDiscovery);
    on<DeviceSelected>(_onDeviceSelected);
  }

  /// Saved TVs first, at the address just scanned when there is one, then the
  /// TVs we do not know.
  List<TvRow> rows(List<TvDevice> scanned) {
    final seen = <String, TvDevice>{};
    final unknown = <TvDevice>[];
    for (final device in scanned) {
      final saved = _knownTvs.quickMatch(device);
      saved == null ? unknown.add(device) : seen[saved.id] = device;
    }
    return [
      for (final tv in _savedTvs.readAll())
        (
          saved: true,
          device: TvDevice(
            id: tv.id,
            name: normalizeIpv4(tv.name) != null
                ? seen[tv.id]?.name ?? tv.name
                : tv.name,
            ipAddress: seen[tv.id]?.ipAddress ?? tv.host,
            port: seen[tv.id]?.port ?? tv.port,
            deviceType: 'android_tv',
          ),
        ),
      for (final device in unknown) (saved: false, device: device),
    ];
  }

  /// Is [device] one we have paired? Nothing changes yet.
  Future<({SavedTv? saved, TvDevice device})> identify(TvDevice device) =>
      _knownTvs.resolve(device);

  /// Connect to a saved TV with its saved pairing.
  Future<void> use(SavedTv tv) async {
    await _savedTvs.update(tv);
    _engine.connectTo(tv);
  }

  /// Resolves a user-typed IPv4 address into a device, or null when invalid.
  ///
  /// Kept out of the state machine: there is no list to update.
  TvDevice? resolveManualIp(String ip) {
    final device = _manualDiscovery.deviceForIp(ip);
    return device == null ? null : _mapper.mapToTvDevice(device);
  }

  Future<void> _onStartDiscovery(
    StartDiscovery event,
    Emitter<DiscoveryState> emit,
  ) async {
    final scan = ++_scan;
    _devices = [];
    emit(const DiscoveryLoading());

    try {
      // Awaited: a scan still running (the engine looking for its TV) would
      // otherwise be joined and then closed under us.
      await _watchDiscoveredTvs.stop();
      if (scan != _scan || emit.isDone) return;
      await emit.forEach<TvDevice>(
        _watchDiscoveredTvs().timeout(
          const Duration(seconds: 12),
          onTimeout: (sink) => sink.close(),
        ),
        onData: (device) {
          _devices.add(device);
          return DiscoveryLoaded(List.unmodifiable(_devices), scanning: true);
        },
        onError: (error, _) => DiscoveryError(error.toString()),
      );
    } catch (e) {
      if (!isClosed) emit(DiscoveryError('Discovery failed: $e'));
      return;
    }

    if (scan != _scan || isClosed || state is DiscoveryError) return;
    emit(
      _devices.isEmpty
          ? const DiscoveryEmpty()
          : DiscoveryLoaded(List.unmodifiable(_devices)),
    );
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
