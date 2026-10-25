import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/drivers/driver_exception.dart';
import '../../../../core/logger/app_logger.dart';
import '../../../discovery/domain/entities/tv_device.dart';
import '../../domain/repositories/remote_repository.dart';
import 'remote_event.dart';
import 'remote_state.dart';

/// Owns the remote screen's connection status and forwards key presses.
///
/// Connection itself is driven by the auto-connect flow; this bloc reacts to
/// what the repository reports and never starts a pairing handshake.
final class RemoteBloc extends Bloc<RemoteEvent, RemoteState> {
  RemoteBloc(this._repository, this._forgetTv)
    : super(const RemoteInitial(_placeholderDevice)) {
    on<RemoteDeviceChanged>(_onDeviceChanged);
    on<RemoteCommandIssued>(_onCommandIssued);
    on<RemoteConnectRequested>(_onConnectRequested);
    on<RemoteConnectionLost>(_onConnectionLost);
    on<RemoteForgetRequested>(_onForgetRequested);
  }

  final RemoteRepository _repository;

  /// Injected as a plain callback so the bloc is testable without Hive.
  final Future<void> Function(String deviceId) _forgetTv;

  static const _placeholderDevice = TvDevice(
    id: '',
    name: '',
    ipAddress: '',
    port: 6466,
    deviceType: 'android_tv',
  );

  Future<void> _onDeviceChanged(
    RemoteDeviceChanged event,
    Emitter<RemoteState> emit,
  ) async {
    emit(RemoteConnecting(event.device));
    await _connect(event.device, emit);
  }

  Future<void> _onConnectRequested(
    RemoteConnectRequested event,
    Emitter<RemoteState> emit,
  ) async {
    emit(RemoteConnecting(event.device));
    await _connect(event.device, emit);
  }

  Future<void> _connect(TvDevice device, Emitter<RemoteState> emit) async {
    try {
      await _repository.connect(device);
      emit(RemoteReady(device));
    } on DriverPairingRequiredException catch (error) {
      AppLogger.w('[remote] pairing required', error);
      emit(RemotePairingRequired(device, error.message));
    } catch (error, stackTrace) {
      AppLogger.e('[remote] connect failed', error, stackTrace);
      emit(RemoteFailed(device, _messageOf(error)));
    }
  }

  Future<void> _onConnectionLost(
    RemoteConnectionLost event,
    Emitter<RemoteState> emit,
  ) async {
    final current = state;
    emit(RemoteReconnecting(current.device, 1, 3));
    try {
      await _repository.connect(current.device);
      emit(RemoteReady(current.device));
    } catch (error, stackTrace) {
      AppLogger.w('[remote] reconnect failed', error, stackTrace);
      if (error is DriverPairingRequiredException) {
        emit(RemotePairingRequired(current.device, error.message));
      } else {
        emit(RemoteFailed(current.device, _messageOf(error)));
      }
    }
  }

  Future<void> _onCommandIssued(
    RemoteCommandIssued event,
    Emitter<RemoteState> emit,
  ) async {
    final current = state;
    if (current.status != RemoteConnectionStatus.ready) {
      // Never drop a press silently: tell the user why nothing happened.
      emit(RemoteCommandRejected(current, 'Belum tersambung ke TV'));
      emit(current);
      return;
    }
    try {
      await _repository.sendCommand(current.device, event.command);
    } catch (error, stackTrace) {
      AppLogger.w('[remote] ${event.command.name} failed', error, stackTrace);
      if (error is DriverPairingRequiredException) {
        emit(RemotePairingRequired(current.device, error.message));
        return;
      }
      emit(RemoteCommandRejected(current, _messageOf(error)));
      emit(current);
    }
  }

  Future<void> _onForgetRequested(
    RemoteForgetRequested event,
    Emitter<RemoteState> emit,
  ) async {
    final device = state.device;
    await _forgetTv(device.id);
    emit(RemoteInitial(device));
  }

  static String _messageOf(Object error) {
    if (error is DriverException) return error.message;
    return error.toString();
  }
}
