import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';

import '../../../../core/logger/app_logger.dart';
import '../bloc/auto_connect_engine.dart';
import '../bloc/auto_connect_state.dart';

/// Exposes [AutoConnectEngine] to the UI and owns its lifecycle.
///
/// The engine holds the decision logic; this bloc only forwards events and
/// mirrors state, so the machine stays testable without Flutter.
@injectable
final class AutoConnectBloc extends Cubit<AutoConnectState> {
  AutoConnectBloc(this._engine) : super(const AutoConnectState.noSavedTv()) {
    _sub = _engine.states.listen((next) {
      if (!isClosed) emit(next);
    });
  }

  final AutoConnectEngine _engine;
  late final dynamic _sub;

  AutoConnectState get current => state;

  /// Called once when the app starts.
  Future<void> start() async {
    AppLogger.d('[auto] start');
    await _engine.start();
  }

  /// Retry after a failure — the "Coba lagi" button.
  Future<void> retry() async {
    AppLogger.d('[auto] retry');
    await _engine.onResumed();
  }

  /// A pairing flow just succeeded. Forget any previous state (including
  /// `pairingRequired`) and connect with the certificate that was just stored,
  /// so the user lands on the remote instead of being sent back to discovery.
  Future<void> onPairingCompleted() async {
    AppLogger.i('[auto] pairing completed; reconnecting');
    await _engine.start();
  }

  /// The app came back to the foreground, or the network changed.
  Future<void> onResumed() async {
    AppLogger.d('[auto] resumed');
    await _engine.onResumed();
  }

  /// The app went to the background: stop any reconnect loop.
  void onPaused() => _engine.suspend();

  /// A live connection dropped; retry with the bounded backoff.
  Future<void> onConnectionLost() async {
    await _engine.reconnectAfterDrop();
  }

  @override
  Future<void> close() async {
    await _sub.cancel();
    await _engine.dispose();
    return super.close();
  }
}
