import 'dart:async';

import '../../../../core/drivers/driver_exception.dart';
import '../../../../core/logger/app_logger.dart';
import '../../domain/entities/saved_tv.dart';
import 'auto_connect_state.dart';

/// The connection to one TV at a time.
abstract interface class RemoteLink {
  /// One attempt at [tv]'s address. Throws [DriverPairingRequiredException]
  /// when the TV rejects our certificate.
  Future<void> connect(SavedTv tv);
  Future<void> disconnect();

  /// Drop a connection that has gone silent.
  Future<void> dropIfStale();
  bool get isConnected;

  /// Fires whenever a connection goes away, ours included.
  Stream<void> get drops;
}

/// Short mDNS scan; returns the current host of [deviceId], or null when the TV
/// is not advertising.
typedef HostResolver = Future<String?> Function(String deviceId);

/// The remembered TVs.
abstract interface class SavedTvGateway {
  /// The last used TV.
  SavedTv? read();
  SavedTv? byId(String id);

  /// Replaces the entry where it is; no-op if there is none.
  Future<void> update(SavedTv tv);

  /// Upserts [tv] as the last used.
  Future<void> write(SavedTv tv);
}

/// The only owner of the remote connection.
///
/// Free of Flutter and Hive so the whole decision tree can be tested with fakes.
/// One loop runs at a time; [_generation] makes an older one go quiet.
final class AutoConnectEngine {
  AutoConnectEngine({
    required SavedTvGateway gateway,
    required RemoteLink link,
    required HostResolver resolver,
    this.backoff = const [
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
      Duration(seconds: 15),
      Duration(seconds: 30),
    ],
    this.unreachableAfter = const Duration(seconds: 6),
    this.rejectionRetryAfter = const Duration(seconds: 1),
  }) : _gateway = gateway,
       _link = link,
       _resolver = resolver {
    _drops = _link.drops.listen((_) => _onDrop());
  }

  final SavedTvGateway _gateway;
  final RemoteLink _link;
  final HostResolver _resolver;

  /// Waits between rounds; the last one repeats.
  final List<Duration> backoff;
  final Duration unreachableAfter;
  final Duration rejectionRetryAfter;

  final _states = StreamController<AutoConnectState>.broadcast();
  late final StreamSubscription<void> _drops;

  AutoConnectState _state = const AutoConnectState.noSavedTv();
  AutoConnectState get state => _state;
  Stream<AutoConnectState> get states => _states.stream;

  SavedTv? _current;
  int _generation = 0;
  bool _suspended = false;
  Timer? _slow;
  Timer? _pause;

  void start() {
    final saved = _gateway.read();
    if (saved != null && saved.paired) connectTo(saved);
  }

  void connectTo(SavedTv tv) {
    _current = tv;
    _restart();
  }

  void retry() => _restart();

  Future<void> stop() async {
    _cancel();
    _current = null;
    _emit(const AutoConnectState.noSavedTv());
    await _link.disconnect();
  }

  /// Stop the loop while in the background; a live connection stays.
  void suspend() {
    _suspended = true;
    _cancel();
  }

  Future<void> onResumed() async {
    _suspended = false;
    if (_current == null) return;
    if (_state is AutoConnectReady) {
      final generation = _generation;
      await _link.dropIfStale();
      if (generation != _generation || _link.isConnected) return;
    }
    _restart();
  }

  Future<void> dispose() async {
    _cancel();
    await _drops.cancel();
    await _states.close();
  }

  void _onDrop() {
    // Still connected: the event is about a connection we replaced.
    if (_state is AutoConnectReady && !_suspended && !_link.isConnected) {
      _restart();
    }
  }

  void _cancel() {
    _generation++;
    _slow?.cancel();
    // A loop waiting on this timer is simply never resumed.
    _pause?.cancel();
  }

  void _restart() {
    final tv = _current;
    if (tv == null) return;
    _cancel();
    _emit(AutoConnectState.connecting(tv));
    // onResumed runs the loop.
    if (_suspended) return;
    _slow = Timer(unreachableAfter, _markUnreachable);
    unawaited(_run(_generation));
  }

  Future<void> _run(int generation) async {
    if (await _attempt(generation)) return;
    _markUnreachable();
    for (var round = 0; ; round++) {
      await _rescan(generation);
      if (await _attempt(generation)) return;
      await _wait(backoff[round < backoff.length ? round : backoff.length - 1]);
    }
  }

  /// True when the loop is over: connected, rejected or superseded.
  Future<bool> _attempt(int generation) async {
    for (var rejected = false; ; rejected = true) {
      if (generation != _generation) return true;
      try {
        await _link.connect(_current!);
        if (generation != _generation) return true;
        await _remember();
        if (generation != _generation) return true;
        // It may have dropped while we were writing.
        if (!_link.isConnected) return false;
        _slow?.cancel();
        _emit(AutoConnectState.ready(_current!));
        return true;
      } on DriverPairingRequiredException catch (error) {
        if (generation != _generation) return true;
        AppLogger.w('[auto] TV rejected our certificate', error);
        // Once can also be a TV that is restarting.
        if (rejected) {
          await _onRejected(generation);
          return true;
        }
        await _wait(rejectionRetryAfter);
      } catch (error, stackTrace) {
        if (generation != _generation) return true;
        AppLogger.w('[auto] ${_current!.host} failed', error, stackTrace);
        return false;
      }
    }
  }

  Future<void> _onRejected(int generation) async {
    _slow?.cancel();
    _emit(AutoConnectState.pairingRequired(_current!));
    // Another device may have taken the old address.
    if (await _rescan(generation) && generation == _generation) _restart();
  }

  /// Stores a changed address; true if it changed.
  Future<bool> _rescan(int generation) async {
    if (generation != _generation) return false;
    final tv = _current!;
    try {
      final host = await _resolver(tv.id);
      if (generation != _generation || host == null || host == tv.host) {
        return false;
      }
      AppLogger.i('[auto] address changed ${tv.host} -> $host');
      _current = tv.copyWith(host: host);
      final stored = _gateway.byId(tv.id);
      if (stored != null) await _gateway.update(stored.copyWith(host: host));
      return true;
    } catch (error, stackTrace) {
      AppLogger.w('[auto] rescan failed', error, stackTrace);
      return false;
    }
  }

  /// Marks the current TV as last used, unless it was forgotten meanwhile.
  Future<void> _remember() async {
    if (_gateway.byId(_current!.id) == null) return;
    _current = _current!.copyWith(lastConnectedAt: DateTime.now());
    try {
      await _gateway.write(_current!);
    } catch (error, stackTrace) {
      AppLogger.w('[auto] could not store the TV', error, stackTrace);
    }
  }

  Future<void> _wait(Duration duration) {
    final done = Completer<void>();
    _pause = Timer(duration, done.complete);
    return done.future;
  }

  void _markUnreachable() {
    if (_state is AutoConnectConnecting) {
      _emit(AutoConnectState.unreachable(_current!));
    }
  }

  void _emit(AutoConnectState next) {
    if (next == _state) return;
    _state = next;
    if (!_states.isClosed) _states.add(next);
  }
}
