import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';
import '../../domain/repositories/remote_repository.dart';
import 'remote_event.dart';
import 'remote_state.dart';

@injectable
final class RemoteBloc extends Bloc<RemoteEvent, RemoteState> {
  final RemoteRepository _repository;

  RemoteBloc(this._repository) : super(const RemoteInitial()) {
    on<RemoteDeviceChanged>(_onDeviceChanged);
    on<RemoteCommandIssued>(_onCommandIssued);
  }

  void _onDeviceChanged(RemoteDeviceChanged event, Emitter<RemoteState> emit) {
    emit(RemoteReady(event.device));
  }

  Future<void> _onCommandIssued(
    RemoteCommandIssued event,
    Emitter<RemoteState> emit,
  ) async {
    final current = state;
    if (current is! RemoteReady) return;
    try {
      await _repository.sendCommand(current.device, event.command);
      emit(RemoteReady(current.device));
    } catch (e) {
      emit(RemoteError(e.toString()));
    }
  }
}
