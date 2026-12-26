import 'dart:async';
import 'dart:typed_data';

import '../../../constants/android_tv_constants.dart';
import '../../../enums/remote_command.dart';
import '../../../logger/app_logger.dart';
import '../../driver_exception.dart';
import '../android_keycodes.dart';
import '../protocol/android_tv_message_codec.dart';
import '../protocol/generated/remotemessage.pb.dart';
import '../transport/android_tv_transport.dart';

/// How far the 6466 handshake has progressed.
enum AndroidTvRemoteStage {
  idle,

  /// Opening the TLS connection with the stored client certificate.
  connecting,

  /// Sent `remote_configure`, waiting for `remote_start`.
  configuring,

  /// `remote_start` received; the TV accepts commands. Pings are answered.
  ready,

  /// Terminal failure: of the handshake (thrown by
  /// [AndroidTvRemoteSession.start]) or later (see
  /// [AndroidTvRemoteSession.onClosed]).
  failed,
}

/// Feature bits the TV advertises in `RemoteConfigure.code1`.
///
/// Mirrors `remote.py::Feature`. Only the flags we actually ask for matter; the
/// client sends `active_features & supported_features` back.
abstract final class RemoteFeature {
  static const int ping = 1 << 0;
  static const int key = 1 << 1;
  static const int ime = 1 << 2;
  static const int voice = 1 << 3;
  static const int unknown1 = 1 << 4;
  static const int power = 1 << 5;
  static const int volume = 1 << 6;
  static const int appLink = 1 << 9;
}

/// Remote-control half of Android TV Remote v2 (`remote.RemoteMessage` over TLS
/// on 6466), for a TV that has already been paired.
///
/// Mirrors `androidtvremote2/remote.py::RemoteProtocol`:
///
///   1. TV sends `remote_configure{code1: supported_features}`.
///   2. Client replies `remote_configure{code1: active & supported}` plus its
///      own `device_info`.
///   3. TV sends `remote_set_active{}`; client replies `remote_set_active{active}`.
///   4. TV sends `remote_start{started: true}` -> ready.
///   5. TV sends `remote_ping_request{val1, val2}`; client must answer
///      `remote_ping_response{val1}` with the same `val1`, or the TV drops the
///      connection after a few unanswered pings.
///
/// The TV stores exactly one client identity, so a rejected certificate surfaces
/// as [DriverPairingRequiredException], not a generic connection error.
final class AndroidTvRemoteSession {
  AndroidTvRemoteSession({
    required AndroidTvTransport transport,
    this.stageTimeout = AndroidTvConstants.remoteStageTimeout,
    this.keepaliveTimeout = AndroidTvConstants.remoteKeepaliveTimeout,
    this.onMessage,
  }) : _transport = transport;

  final AndroidTvTransport _transport;

  /// How long each handshake stage may take before it is declared failed.
  final Duration stageTimeout;

  /// Close the socket if the TV sends nothing for this long. The reference uses
  /// 16 s (the TV pings every 5 s), so anything near that is safe.
  final Duration keepaliveTimeout;

  /// Called with a human-readable description of every message, both directions.
  final void Function(String direction, String description)? onMessage;

  /// Called once if a ready session dies on its own, never after [close].
  void Function(DriverException reason)? onClosed;

  /// When the TV was last heard from.
  DateTime? get lastReceivedAt => _lastReceivedAt;
  DateTime? _lastReceivedAt;
  bool _receivedMessage = false;

  final _codec = AndroidTvMessageCodec();
  StreamSubscription<Uint8List>? _subscription;

  /// Received messages not yet consumed by [_next].
  final _pending = <RemoteMessage>[];
  Completer<RemoteMessage>? _waiter;
  Object? _failure;
  bool _closed = false;

  Timer? _keepaliveTimer;
  Timer? _idleTimer;

  bool _started = false;
  AndroidTvRemoteStage _stage = AndroidTvRemoteStage.idle;
  int _activeFeatures = 0;
  int _supportedFeatures = 0;
  int _pingsAnswered = 0;

  AndroidTvRemoteStage get stage => _stage;

  /// Number of `remote_ping_request` messages answered so far.
  int get pingsAnswered => _pingsAnswered;

  /// `RemoteConfigure.code1` advertised by the TV.
  int get supportedFeatures => _supportedFeatures;

  /// Features we asked for and the TV accepted.
  int get activeFeatures => _activeFeatures;

  /// `remote_start.started` — whether the TV reported being powered on.
  bool isOn = false;

  /// Model/vendor reported by the TV, if any.
  String? model;
  String? vendor;

  /// Connect and complete the handshake. Returns once the stage is [ready].
  Future<void> start({
    required String host,
    int port = AndroidTvConstants.remotePort,
  }) async {
    if (_started) throw StateError('Remote session already started');
    _started = true;

    try {
      _stage = AndroidTvRemoteStage.connecting;
      AppLogger.i('[remote] connecting to $host:$port');
      await _transport.connect(host, port);
      // close() during the connect could not reach the socket yet.
      if (_closed) {
        await _transport.disconnect();
        throw const DriverConnectionException(
          'Session closed while connecting',
        );
      }
      _subscription = _transport.incomingMessages.listen(
        _onChunk,
        onError: _onTransportError,
        onDone: _onTransportDone,
        cancelOnError: false,
      );

      _stage = AndroidTvRemoteStage.configuring;
      final configure = await _next('remote_configure');
      _handleConfigure(configure);

      // The TV may or may not send remote_set_active first; the reference
      // answers it whenever it arrives. Wait for remote_start, answering
      // anything else that shows up in between.
      final started = await _awaitRemoteStart();
      if (_failure case final failure?) {
        throw _stageError('ready', failure);
      }

      isOn = started.remoteStart.started;
      _stage = AndroidTvRemoteStage.ready;
      _resetIdleTimer();
      AppLogger.i(
        '[remote] ready (supported=0x${_supportedFeatures.toRadixString(16)}, '
        'active=0x${_activeFeatures.toRadixString(16)}, isOn=$isOn)',
      );
    } catch (error, stackTrace) {
      _stage = AndroidTvRemoteStage.failed;
      AppLogger.e('[remote] handshake failed', error, stackTrace);
      rethrow;
    }
  }

  Future<void> close() async {
    _closed = true;
    _keepaliveTimer?.cancel();
    _idleTimer?.cancel();
    await _subscription?.cancel();
    _subscription = null;
    final waiter = _waiter;
    _waiter = null;
    if (waiter != null && !waiter.isCompleted) {
      waiter.completeError(const DriverConnectionException('Session closed'));
    }
    await _transport.disconnect();
  }

  /// Send one key press.
  ///
  /// Mirrors `remote.py::send_key_command`: a single `remote_key_inject` with the
  /// `RemoteKeyCode` and `direction = SHORT` (one tap, no long press). No reply
  /// is expected from the TV.
  ///
  /// Throws [DriverConnectionException] unless the session is [ready]; silently
  /// dropping a key press would look like a dead remote to the user.
  Future<void> sendKey(RemoteCommand command) async {
    await sendKeyCode(remoteCommandToAndroidKeyCode(command));
  }

  /// Send one key press by raw Android key code.
  Future<void> sendKeyCode(int keyCode) async {
    if (_stage != AndroidTvRemoteStage.ready) {
      throw DriverConnectionException(
        'Cannot send key $keyCode while the session is ${_stage.name}',
      );
    }
    final message = RemoteMessage(
      remoteKeyInject: RemoteKeyInject(
        keyCode: RemoteKeyCode.valueOf(keyCode),
        direction: RemoteDirection.SHORT,
      ),
    );
    await _send(message);
  }

  // --- protocol ------------------------------------------------------------

  /// Features the reference asks for with `enable_ime = true`, `enable_voice =
  /// false` (the default in our app): PING | KEY | POWER | VOLUME | APP_LINK | IME.
  static const int requestedFeatures =
      RemoteFeature.ping |
      RemoteFeature.key |
      RemoteFeature.power |
      RemoteFeature.volume |
      RemoteFeature.appLink |
      RemoteFeature.ime;

  void _handleConfigure(RemoteMessage configure) {
    final cfg = configure.remoteConfigure;
    _supportedFeatures = cfg.code1;
    model = cfg.deviceInfo.model.isEmpty ? null : cfg.deviceInfo.model;
    vendor = cfg.deviceInfo.vendor.isEmpty ? null : cfg.deviceInfo.vendor;
    _activeFeatures = requestedFeatures & _supportedFeatures;

    AppLogger.i(
      '[remote] TV supports 0x${_supportedFeatures.toRadixString(16)} '
      '($model / $vendor); we use 0x${_activeFeatures.toRadixString(16)}',
    );
    if (_supportedFeatures & RemoteFeature.key == 0) {
      AppLogger.w('[remote] TV does not advertise key injection');
    }

    // Reference: code1 = active features, device_info identifies the client.
    final reply = RemoteMessage(
      remoteConfigure: RemoteConfigure(
        code1: _activeFeatures,
        deviceInfo: RemoteDeviceInfo(
          unknown1: 1,
          unknown2: '1',
          packageName: AndroidTvConstants.remoteClientPackage,
          appVersion: AndroidTvConstants.remoteClientVersion,
        ),
      ),
    );
    _reply(reply);
  }

  /// Wait for `remote_start`, answering `remote_set_active` and pings meanwhile.
  Future<RemoteMessage> _awaitRemoteStart() async {
    final deadline = DateTime.now().add(stageTimeout);
    while (true) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining.isNegative) {
        throw DriverConnectionException(
          'No remote_start from the TV within ${stageTimeout.inSeconds}s '
          '(stage: ${_stage.name})',
        );
      }
      final message = await _next('remote_start', timeout: remaining);
      if (message.hasRemoteStart()) return message;

      if (message.hasRemoteSetActive()) {
        // Reference: echo back the feature set we are using.
        _reply(
          RemoteMessage(
            remoteSetActive: RemoteSetActive(active: _activeFeatures),
          ),
        );
      } else if (message.hasRemotePingRequest()) {
        _answerPing(message);
      } else if (message.hasRemoteError()) {
        throw DriverConnectionException(
          'TV reported an error during configuration '
          '(remote_error, value=${message.remoteError.value})',
        );
      } else {
        _describeSideEffects(message);
      }
    }
  }

  void _answerPing(RemoteMessage request) {
    final val1 = request.remotePingRequest.val1;
    _pingsAnswered++;
    _reply(RemoteMessage(remotePingResponse: RemotePingResponse(val1: val1)));
  }

  /// Handle messages that arrive after [AndroidTvRemoteStage.ready].
  void _onReadyMessage(RemoteMessage message) {
    if (message.hasRemotePingRequest()) {
      _answerPing(message);
    } else if (message.hasRemoteError()) {
      AppLogger.w('[remote] TV error: ${message.remoteError}');
    } else {
      _describeSideEffects(message);
    }
  }

  void _describeSideEffects(RemoteMessage message) {
    if (message.hasRemoteImeKeyInject()) {
      final app = message.remoteImeKeyInject.appInfo.appPackage;
      AppLogger.d('[remote] current app: $app');
    } else if (message.hasRemoteSetVolumeLevel()) {
      final v = message.remoteSetVolumeLevel;
      AppLogger.d('[remote] volume ${v.volumeLevel}/${v.volumeMax}');
    } else {
      AppLogger.d('[remote] <- ${describe(message)} (ignored)');
    }
  }

  // --- wire plumbing -------------------------------------------------------

  Future<void> _send(RemoteMessage message) async {
    final bytes = message.writeToBuffer();
    AppLogger.d('[remote] -> ${describe(message)} (${bytes.length}B)');
    onMessage?.call('->', describe(message));
    try {
      await _transport.send(_codec.encodeFrame(bytes));
    } on DriverException catch (e) {
      _fail(e);
      rethrow;
    }
  }

  /// Protocol replies have no caller to tell; [_send] already failed the
  /// session.
  void _reply(RemoteMessage message) =>
      unawaited(_send(message).catchError((Object _) {}));

  void _onChunk(Uint8List chunk) {
    _lastReceivedAt = DateTime.now();
    _resetIdleTimer();
    final List<Uint8List> payloads;
    try {
      payloads = _codec.addChunk(chunk);
    } on FormatException catch (error, stackTrace) {
      AppLogger.e('[remote] corrupt frame stream', error, stackTrace);
      _fail(
        DriverConnectionException('Corrupt frame stream: ${error.message}'),
      );
      return;
    }
    for (final payload in payloads) {
      final RemoteMessage message;
      try {
        message = RemoteMessage.fromBuffer(payload);
      } catch (error, stackTrace) {
        AppLogger.e('[remote] cannot decode RemoteMessage', error, stackTrace);
        _fail(
          const DriverConnectionException('Malformed RemoteMessage from TV'),
        );
        return;
      }
      AppLogger.d('[remote] <- ${describe(message)}');
      _receivedMessage = true;
      onMessage?.call('<-', describe(message));

      if (_stage == AndroidTvRemoteStage.ready) {
        _onReadyMessage(message);
      } else {
        _deliver(message);
      }
    }
  }

  void _deliver(RemoteMessage message) {
    final waiter = _waiter;
    if (waiter != null && !waiter.isCompleted) {
      _waiter = null;
      waiter.complete(message);
    } else {
      _pending.add(message);
    }
  }

  void _onTransportError(Object error, StackTrace stackTrace) {
    AppLogger.e('[remote] transport error', error, stackTrace);
    _fail(
      error is DriverException
          ? error
          : DriverConnectionException('Connection error: $error'),
    );
  }

  void _onTransportDone() {
    AppLogger.d('[remote] transport closed');
    // A TV that refuses our certificate (TLS 1.3) just hangs up, without ever
    // having said anything.
    _fail(
      _receivedMessage
          ? const DriverConnectionException('The TV closed the connection')
          : const DriverPairingRequiredException(
              'The TV closed the connection. Pair again.',
            ),
    );
  }

  void _fail(DriverException error) {
    if (_closed || _failure != null) return;
    _failure = error;
    _idleTimer?.cancel();
    final waiter = _waiter;
    _waiter = null;
    if (waiter != null && !waiter.isCompleted) {
      waiter.completeError(error, StackTrace.current);
    }
    if (_stage == AndroidTvRemoteStage.ready) {
      _stage = AndroidTvRemoteStage.failed;
      // Deferred: we may be inside one of the transport's own events.
      unawaited(Future.microtask(_transport.disconnect));
      onClosed?.call(error);
    }
  }

  /// Next received message, or an error if the connection died first.
  Future<RemoteMessage> _next(String stageName, {Duration? timeout}) async {
    if (_pending.isNotEmpty) return _pending.removeAt(0);
    final failure = _failure;
    if (failure != null) throw _stageError(stageName, failure);

    final waiter = Completer<RemoteMessage>();
    _waiter = waiter;
    try {
      return await waiter.future.timeout(timeout ?? stageTimeout);
    } on TimeoutException {
      if (identical(_waiter, waiter)) _waiter = null;
      throw DriverConnectionException(
        'No $stageName from the TV within ${(timeout ?? stageTimeout).inSeconds}s',
      );
    } catch (error) {
      throw _stageError(stageName, error);
    }
  }

  DriverException _stageError(String stageName, Object error) {
    final message = error is DriverException ? error.message : '$error';
    if (error is DriverPairingRequiredException) {
      return DriverPairingRequiredException(
        '${error.message} (while waiting for $stageName)',
        cause: error,
      );
    }
    return DriverConnectionException(
      '$message (while waiting for $stageName)',
      cause: error is Exception ? error : null,
    );
  }

  void _resetIdleTimer() {
    _idleTimer?.cancel();
    if (_stage != AndroidTvRemoteStage.ready) return;
    _idleTimer = Timer(keepaliveTimeout, () {
      AppLogger.w(
        '[remote] no traffic for ${keepaliveTimeout.inSeconds}s; closing',
      );
      _fail(const DriverConnectionException('No traffic from the TV'));
    });
  }

  /// Human-readable message type, for logs.
  static String describe(RemoteMessage message) {
    if (message.hasRemoteConfigure()) {
      return 'remote_configure(code1=0x'
          '${message.remoteConfigure.code1.toRadixString(16)})';
    }
    if (message.hasRemoteSetActive()) {
      return 'remote_set_active(active=0x'
          '${message.remoteSetActive.active.toRadixString(16)})';
    }
    if (message.hasRemoteStart()) {
      return 'remote_start(started=${message.remoteStart.started})';
    }
    if (message.hasRemotePingRequest()) {
      return 'remote_ping_request(val1=${message.remotePingRequest.val1})';
    }
    if (message.hasRemotePingResponse()) {
      return 'remote_ping_response(val1=${message.remotePingResponse.val1})';
    }
    if (message.hasRemoteError()) return 'remote_error';
    if (message.hasRemoteSetVolumeLevel()) return 'remote_set_volume_level';
    if (message.hasRemoteImeKeyInject()) return 'remote_ime_key_inject';
    if (message.hasRemoteKeyInject()) return 'remote_key_inject';
    return 'unknown';
  }
}
