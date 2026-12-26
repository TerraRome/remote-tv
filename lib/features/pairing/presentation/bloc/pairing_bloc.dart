import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';
import '../../../../core/discovery/providers/manual/manual_address.dart';
import '../../../../core/drivers/driver_exception.dart';
import '../../../remote/data/saved_tv_store.dart';
import '../../../remote/domain/entities/saved_tv.dart';
import '../../domain/repositories/connection_repository.dart';
import 'pairing_event.dart';
import 'pairing_state.dart';

@injectable
final class PairingBloc extends Bloc<PairingEvent, PairingState> {
  final ConnectionRepository _connectionRepository;
  final SavedTvStore _savedTvStore;

  PairingBloc(this._connectionRepository, this._savedTvStore)
    : super(const PairingIdle()) {
    on<InitiatePairing>(_onInitiatePairing);
    on<EnterPin>(_onEnterPin);
    on<ConfirmPin>(_onConfirmPin);
    on<CancelPairing>(_onCancelPairing);
    on<DisconnectDevice>(_onDisconnect);
  }

  Future<void> _onInitiatePairing(
    InitiatePairing event,
    Emitter<PairingState> emit,
  ) async {
    debugPrint(
      '[PairingBloc] InitiatePairing device=${event.device.id} name=${event.device.name}',
    );
    emit(PairingInProgress(event.device));
    try {
      debugPrint('[PairingBloc] calling startPairing...');
      final session = await _connectionRepository.startPairing(event.device);
      debugPrint(
        '[PairingBloc] startPairing returned sessionId=${session.sessionId}',
      );
      emit(
        PairingAwaitingPin(
          device: event.device,
          sessionId: session.sessionId,
          pin: session.pin,
          expiresAt: session.expiresAt,
        ),
      );
    } catch (error) {
      emit(PairingError(error.toString()));
    }
  }

  void _onEnterPin(EnterPin event, Emitter<PairingState> emit) {
    // Pin entry tracked in state if needed
  }

  Future<void> _onConfirmPin(
    ConfirmPin event,
    Emitter<PairingState> emit,
  ) async {
    final currentState = state;
    if (currentState is PairingAwaitingPin) {
      emit(PairingVerifying(currentState.device));
      try {
        await _connectionRepository.submitPin(
          currentState.sessionId,
          event.pin,
        );
        // Remember this TV so the next launch goes straight to the remote.
        final device = currentState.device;
        final known = _savedTvStore.byId(device.id);
        final tv = SavedTv(
          id: device.id,
          // Do not replace a real name with a typed-in address.
          name: known != null && normalizeIpv4(known.name) == null
              ? known.name
              : device.name,
          host: device.ipAddress,
          port: device.port == 0 ? 6466 : device.port,
          paired: true,
          lastConnectedAt: DateTime.now(),
        );
        await _savedTvStore.write(tv);
        emit(PairingSuccess(tv));
      } catch (error) {
        // A rejected code kills the session: the TV now shows a new one.
        emit(
          PairingError(_messageOf(error), codeRejected: _isRejectedCode(error)),
        );
      }
    }
  }

  /// Only a rejected code means the TV is already showing a new one. A timeout
  /// or a dropped socket leaves the TV's state unknown.
  static bool _isRejectedCode(Object error) {
    if (error is! DriverPairingException) return false;
    return error.code == 'BAD_CODE' || error.code == 'STATUS_BAD_SECRET';
  }

  static String _messageOf(Object error) {
    if (error is DriverException) return error.message;
    return error.toString();
  }

  void _onCancelPairing(CancelPairing event, Emitter<PairingState> emit) {
    emit(const PairingIdle());
  }

  Future<void> _onDisconnect(
    DisconnectDevice event,
    Emitter<PairingState> emit,
  ) async {
    try {
      await _connectionRepository.disconnect(event.deviceId);
      emit(const PairingIdle());
    } catch (error) {
      emit(PairingError(error.toString()));
    }
  }
}
