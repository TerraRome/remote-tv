import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/logger/app_logger.dart';
import '../../domain/repositories/remote_repository.dart';
import 'auto_connect_engine.dart';
import 'auto_connect_state.dart';
import 'remote_event.dart';
import 'remote_state.dart';

/// Mirrors [AutoConnectEngine] for the remote screen and forwards key presses.
final class RemoteBloc extends Bloc<RemoteEvent, RemoteState> {
  RemoteBloc(this._engine, this._repository, this._forgetTv)
    : super(_stateFor(_engine.state) ?? const RemoteConnecting(null)) {
    on<RemoteConnectionChanged>((event, emit) {
      final next = _stateFor(event.connection);
      if (next != null) emit(next);
    });
    on<RemoteCommandIssued>(_onCommandIssued);
    _connection = _engine.states.listen(
      (connection) => add(RemoteConnectionChanged(connection)),
    );
  }

  final AutoConnectEngine _engine;
  final RemoteRepository _repository;

  /// Injected as a plain callback so the bloc is testable without Hive.
  final Future<void> Function(String deviceId) _forgetTv;

  late final StreamSubscription<AutoConnectState> _connection;

  static RemoteState? _stateFor(AutoConnectState connection) =>
      switch (connection) {
        // The screen is about to be left; keep what it shows.
        AutoConnectNoSavedTv() => null,
        AutoConnectConnecting(:final tv) => RemoteConnecting(tv),
        AutoConnectReady(:final tv) => RemoteReady(tv),
        AutoConnectUnreachable(:final tv) => RemoteUnreachable(tv),
        AutoConnectPairingRequired(:final tv) => RemotePairingRequired(tv),
      };

  void retry() => _engine.retry();

  /// Not an event: the page navigates only once the TV is really gone.
  Future<void> forget() async {
    final id = state.tv?.id;
    await _engine.stop();
    if (id == null) return;
    try {
      await _forgetTv(id);
    } catch (error, stackTrace) {
      AppLogger.e('[remote] forget failed', error, stackTrace);
    }
  }

  Future<void> _onCommandIssued(
    RemoteCommandIssued event,
    Emitter<RemoteState> emit,
  ) async {
    // Never drop a press silently: tell the user why nothing happened.
    void reject() {
      final current = state;
      emit(RemoteCommandRejected(current, 'Belum tersambung ke TV'));
      emit(current);
    }

    if (state.status != RemoteConnectionStatus.ready) return reject();
    try {
      await _repository.sendCommand(event.command);
    } catch (error, stackTrace) {
      AppLogger.w('[remote] ${event.command.name} failed', error, stackTrace);
      reject();
    }
  }

  @override
  Future<void> close() async {
    await _connection.cancel();
    return super.close();
  }
}
