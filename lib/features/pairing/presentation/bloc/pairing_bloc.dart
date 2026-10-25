import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';
import '../../../../core/drivers/driver_exception.dart';
import '../../domain/repositories/connection_repository.dart';
import 'pairing_event.dart';
import 'pairing_state.dart';

@injectable
final class PairingBloc extends Bloc<PairingEvent, PairingState> {
  final ConnectionRepository _connectionRepository;

  PairingBloc(this._connectionRepository) : super(const PairingIdle()) {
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
        '[PairingBloc] startPairing returned sessionId=${session.sessionId} pin=${session.pin}',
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
        emit(PairingSuccess(currentState.device));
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
