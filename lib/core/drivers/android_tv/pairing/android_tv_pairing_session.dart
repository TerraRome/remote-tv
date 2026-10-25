import 'dart:async';
import 'dart:typed_data';

import '../../../constants/android_tv_constants.dart';
import '../../../logger/app_logger.dart';
import '../../driver_exception.dart';
import '../protocol/android_tv_message_codec.dart';
import '../protocol/generated/polo.pb.dart';
import '../transport/android_tv_transport.dart';
import 'pairing_secret.dart';

/// How far the pairing handshake has progressed.
enum AndroidTvPairingStage {
  idle,

  /// Opening the TLS connection on 6467.
  connecting,

  /// Sent `pairing_request`, waiting for `pairing_request_ack`.
  pairingRequest,

  /// Sent `options`, waiting for the TV's `options`.
  options,

  /// Sent `configuration`, waiting for `configuration_ack`.
  configuration,

  /// Handshake done. The TV is showing the code; waiting for the user to type it.
  awaitingCode,

  /// The code was submitted and the secret is in flight.
  verifying,

  /// `secret_ack` received with `STATUS_OK`.
  paired,

  /// Terminal failure; see the exception thrown by [AndroidTvPairingSession.start].
  failed,
}

/// Pairing half of Android TV Remote v2 (`polo.wire.protobuf` over TLS on 6467).
///
/// Mirrors `androidtvremote2/pairing.py` exactly:
///
///   1. send `pairing_request`   -> `pairing_request_ack`
///   2. send `options`           -> server `options`
///   3. send `configuration`     -> `configuration_ack`
///
/// Every outbound message carries `protocol_version = 2` and `STATUS_OK`
/// (`_create_message()` in the reference). The handshake stops once
/// `configuration_ack` arrives: at that point the TV displays the pairing code
/// and waits for the user, which is where T5b picks up.
///
/// The TV's certificate is captured right after the handshake because
/// computing the pairing secret (T5b) needs its RSA public numbers.
final class AndroidTvPairingSession {
  AndroidTvPairingSession({
    required AndroidTvTransport transport,
    required this.clientCertificatePem,
    this.clientName = AndroidTvConstants.clientName,
    this.stageTimeout = AndroidTvConstants.pairingStageTimeout,
    this.userTimeout = AndroidTvConstants.pairingUserTimeout,
    this.onRawFrame,
  }) : _transport = transport;

  final AndroidTvTransport _transport;

  /// Called with every decoded server payload, verbatim. Used by
  /// `tool/pair_probe.dart` to record golden frames; the app leaves it null.
  final void Function(Uint8List payload)? onRawFrame;

  /// PEM of our own client certificate, the same one the TLS handshake used.
  /// Its RSA public numbers are half of the pairing secret.
  final String clientCertificatePem;

  final String clientName;
  final Duration stageTimeout;

  /// How long the user may sit on the code screen before the session is dropped.
  final Duration userTimeout;

  final _codec = AndroidTvMessageCodec();
  StreamSubscription<Uint8List>? _subscription;

  /// Received messages not yet consumed by [_next]. A plain queue instead of a
  /// stream so a response that arrives before the session starts waiting is not
  /// lost.
  final _pending = <OuterMessage>[];
  Completer<OuterMessage>? _waiter;
  Object? _failure;
  bool _closed = false;

  Timer? _idleTimer;
  bool _timedOut = false;

  bool _started = false;
  AndroidTvPairingStage _stage = AndroidTvPairingStage.idle;

  AndroidTvPairingStage get stage => _stage;

  /// True when the user let the code screen sit past [userTimeout]; the caller
  /// must start a fresh session (the TV shows a new code).
  bool get timedOut => _timedOut;

  final int _createdAt = DateTime.now().microsecondsSinceEpoch;

  String get sessionId => 'pair_$_createdAt';

  /// DER of the TV's certificate from the TLS handshake. Kept in memory for the
  /// secret computation in T5b; never persisted by this class.
  Uint8List? serverCertificateDer;

  /// Start the handshake and return once the TV is showing the pairing code.
  Future<void> start({
    required String host,
    int port = AndroidTvConstants.pairingPort,
  }) async {
    if (_started) throw StateError('Pairing session already started');
    _started = true;

    try {
      _stage = AndroidTvPairingStage.connecting;
      AppLogger.i('[pair] connecting to $host:$port');
      await _transport.connect(host, port);
      serverCertificateDer = _transport.serverCertificateDer;
      if (serverCertificateDer == null) {
        AppLogger.w('[pair] TV presented no certificate; T5b secret will fail');
      }

      _subscription = _transport.incomingMessages.listen(
        _onChunk,
        onError: _onTransportError,
        onDone: _onTransportDone,
        cancelOnError: false,
      );

      _stage = AndroidTvPairingStage.pairingRequest;
      await _exchange(
        _pairingRequest(),
        (m) => m.hasPairingRequestAck(),
        'pairing_request_ack',
      );

      _stage = AndroidTvPairingStage.options;
      await _exchange(_options(), (m) => m.hasOptions(), 'options');

      _stage = AndroidTvPairingStage.configuration;
      await _exchange(
        _configuration(),
        (m) => m.hasConfigurationAck(),
        'configuration_ack',
      );

      _stage = AndroidTvPairingStage.awaitingCode;
      AppLogger.i('[pair] handshake complete; the TV is showing the code');
      _startIdleTimer();
    } catch (error, stackTrace) {
      _stage = AndroidTvPairingStage.failed;
      AppLogger.e('[pair] handshake failed', error, stackTrace);
      rethrow;
    }
  }

  /// Drop the session if the user never types the code. The TV keeps the code on
  /// screen for its own lifetime, but our socket would go stale.
  void _startIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = Timer(userTimeout, () {
      if (_stage != AndroidTvPairingStage.awaitingCode) return;
      _timedOut = true;
      _stage = AndroidTvPairingStage.failed;
      AppLogger.w(
        '[pair] no code entered within ${userTimeout.inSeconds}s; dropping session',
      );
      unawaited(_transport.disconnect());
    });
  }

  void _cancelIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  /// Whether [code] is a well-formed pairing code: exactly 6 hexadecimal
  /// symbols, either case. Mirrors the reference's `len == 6` + `bytes.fromhex`
  /// check, which runs before anything is sent.
  static bool isValidCode(String code) =>
      _isSixHexSymbols(code.trim().toUpperCase());

  /// Submit the code displayed on the TV and complete pairing.
  ///
  /// Mirrors `pairing.py::async_finish_pairing`:
  ///   * the code must be exactly 6 hexadecimal symbols (`bytes.fromhex` in the
  ///     reference, so upper and lower case are both accepted),
  ///   * the secret is SHA-256 over both RSA public keys plus `code[2:]`,
  ///   * the first digest byte must equal `int(code[0:2], 16)`; a mismatch is
  ///     rejected locally, before anything is sent,
  ///   * only then is `secret` sent, and `secret_ack` awaited.
  ///
  /// The socket is *not* reopened: this runs on the connection that [start]
  /// established. Call [close] afterwards on success.
  Future<void> submitCode(String code) async {
    if (_stage != AndroidTvPairingStage.awaitingCode) {
      throw DriverPairingException(
        'Cannot submit a code while the session is ${_stage.name}',
      );
    }

    final normalized = code.trim().toUpperCase();
    if (!_isSixHexSymbols(normalized)) {
      // Reference rejects this without touching the wire.
      throw DriverPairingException(
        'Pairing code must be exactly 6 hexadecimal symbols, got "$code"',
      );
    }

    final serverDer = serverCertificateDer;
    if (serverDer == null) {
      throw const DriverPairingException(
        'The TV certificate from the handshake is missing; restart pairing',
      );
    }

    _cancelIdleTimer();
    _stage = AndroidTvPairingStage.verifying;

    final Uint8List secret;
    try {
      secret = PairingSecret.compute(
        clientCertificatePem: clientCertificatePem,
        serverCertificateDer: serverDer,
        code: normalized,
      );
    } catch (error, stackTrace) {
      _stage = AndroidTvPairingStage.failed;
      AppLogger.e(
        '[pair] cannot compute the pairing secret',
        error,
        stackTrace,
      );
      throw DriverPairingException(
        'Cannot compute the pairing secret: $error',
        cause: error is Exception ? error : null,
      );
    }

    if (!PairingSecret.matchesCodePrefix(secret, normalized)) {
      // The reference raises InvalidAuth here and never sends a secret.
      AppLogger.w(
        '[pair] code $normalized does not match the certificate pair',
      );
      _stage = AndroidTvPairingStage.failed;
      await _closeAfterRejection();
      throw const DriverPairingException(
        'That code does not match this TV. The TV is showing a new code now; '
        'start pairing again.',
        code: 'BAD_CODE',
      );
    }

    final message = _createMessage();
    message.ensureSecret().secret = secret;
    // Send first, then wait: `_deliver` queues a response that arrives before a
    // waiter is attached, so there is no race and no unattended future.
    final OuterMessage response;
    try {
      await _send(message);
      response = await _next('secret_ack');
    } catch (error, stackTrace) {
      _stage = AndroidTvPairingStage.failed;
      AppLogger.e('[pair] no secret_ack', error, stackTrace);
      rethrow;
    }

    if (response.status != OuterMessage_Status.STATUS_OK) {
      _stage = AndroidTvPairingStage.failed;
      AppLogger.w('[pair] TV rejected the secret with ${response.status.name}');
      await _closeAfterRejection();
      throw DriverPairingException(
        'The TV rejected the pairing code (${response.status.name})',
        code: response.status.name,
      );
    }
    if (!response.hasSecretAck()) {
      _stage = AndroidTvPairingStage.failed;
      throw DriverPairingException(
        'Expected secret_ack from the TV, got ${_describe(response)}',
      );
    }

    _stage = AndroidTvPairingStage.paired;
    AppLogger.i('[pair] secret accepted; pairing complete');
  }

  /// After a rejected secret the TV answers once with a bad status and then
  /// stays silent on that socket, so the connection is useless: drop it.
  Future<void> _closeAfterRejection() async {
    try {
      await _transport.disconnect();
    } catch (error, stackTrace) {
      AppLogger.w('[pair] close after rejection failed', error, stackTrace);
    }
  }

  static bool _isSixHexSymbols(String code) =>
      code.length == 6 && RegExp(r'^[0-9A-F]{6}$').hasMatch(code);

  Future<void> close() async {
    _closed = true;
    _cancelIdleTimer();
    await _subscription?.cancel();
    _subscription = null;
    _waiter = null;
    await _transport.disconnect();
  }

  // --- message construction (verbatim from pairing.py) ----------------------

  /// `pairing.py::_create_message()`.
  OuterMessage _createMessage() =>
      OuterMessage(protocolVersion: 2, status: OuterMessage_Status.STATUS_OK);

  OuterMessage _pairingRequest() {
    final message = _createMessage();
    message.ensurePairingRequest()
      ..clientName = clientName
      ..serviceName = 'atvremote';
    return message;
  }

  OuterMessage _options() {
    final message = _createMessage();
    final options = message.ensureOptions()
      ..preferredRole = Options_RoleType.ROLE_TYPE_INPUT;
    options.inputEncodings.add(
      Options_Encoding(
        type: Options_Encoding_EncodingType.ENCODING_TYPE_HEXADECIMAL,
        symbolLength: 6,
      ),
    );
    return message;
  }

  OuterMessage _configuration() {
    final message = _createMessage();
    final configuration = message.ensureConfiguration()
      ..clientRole = Options_RoleType.ROLE_TYPE_INPUT;
    configuration.ensureEncoding()
      ..type = Options_Encoding_EncodingType.ENCODING_TYPE_HEXADECIMAL
      ..symbolLength = 6;
    return message;
  }

  // --- wire plumbing --------------------------------------------------------

  /// Send [request] and wait for the message matching [matches].
  Future<void> _exchange(
    OuterMessage request,
    bool Function(OuterMessage) matches,
    String stageName,
  ) async {
    await _send(request);
    final response = await _next(stageName);
    if (response.status != OuterMessage_Status.STATUS_OK) {
      throw DriverPairingException(
        'TV rejected $stageName with ${response.status.name}',
      );
    }
    if (!matches(response)) {
      throw DriverPairingException(
        'Expected $stageName from the TV, got ${_describe(response)}',
      );
    }
  }

  Future<void> _send(OuterMessage message) async {
    final bytes = message.writeToBuffer();
    AppLogger.i(
      '[pair] -> ${_describe(message)} '
      '(v${message.protocolVersion}, ${message.status.name}, ${bytes.length}B)',
    );
    await _transport.send(_codec.encodeFrame(bytes));
  }

  void _onChunk(Uint8List chunk) {
    final List<Uint8List> payloads;
    try {
      payloads = _codec.addChunk(chunk);
    } on FormatException catch (error, stackTrace) {
      AppLogger.e('[pair] corrupt frame stream', error, stackTrace);
      _fail(DriverPairingException('Corrupt frame stream: ${error.message}'));
      return;
    }
    for (final payload in payloads) {
      final OuterMessage message;
      try {
        message = OuterMessage.fromBuffer(payload);
      } catch (error, stackTrace) {
        AppLogger.e('[pair] cannot decode OuterMessage', error, stackTrace);
        _fail(
          const DriverPairingException('Malformed polo.OuterMessage from TV'),
        );
        return;
      }
      AppLogger.i(
        '[pair] <- ${_describe(message)} '
        '(v${message.protocolVersion}, ${message.status.name})',
      );
      onRawFrame?.call(payload);
      _deliver(message);
    }
  }

  void _deliver(OuterMessage message) {
    final waiter = _waiter;
    if (waiter != null && !waiter.isCompleted) {
      _waiter = null;
      waiter.complete(message);
    } else {
      _pending.add(message);
    }
  }

  void _onTransportError(Object error, StackTrace stackTrace) {
    AppLogger.e('[pair] transport error', error, stackTrace);
    _fail(
      error is DriverException
          ? error
          : DriverPairingException('Connection error while pairing: $error'),
    );
  }

  void _onTransportDone() {
    AppLogger.d('[pair] transport closed');
    _fail(
      const DriverPairingException('Connection closed by the TV while pairing'),
    );
  }

  void _fail(DriverException error) {
    if (_closed || _failure != null) return;
    _failure = error;
    final waiter = _waiter;
    _waiter = null;
    if (waiter != null && !waiter.isCompleted) {
      waiter.completeError(error, StackTrace.current);
    }
  }

  /// Next received message, or an error if the connection died first.
  Future<OuterMessage> _next(String stageName) async {
    if (_pending.isNotEmpty) return _pending.removeAt(0);
    final failure = _failure;
    if (failure != null) throw _stageError(stageName, failure);

    final waiter = Completer<OuterMessage>();
    _waiter = waiter;
    try {
      return await waiter.future.timeout(stageTimeout);
    } on TimeoutException {
      if (identical(_waiter, waiter)) _waiter = null;
      throw DriverPairingException(
        'No $stageName from the TV within ${stageTimeout.inSeconds}s',
      );
    } catch (error) {
      throw _stageError(stageName, error);
    }
  }

  DriverPairingException _stageError(String stageName, Object error) {
    if (error is DriverPairingException) {
      return DriverPairingException(
        '${error.message} (while waiting for $stageName)',
        cause: error,
      );
    }
    if (error is DriverException) {
      return DriverPairingException(
        '${error.message} (while waiting for $stageName)',
        cause: error,
      );
    }
    return DriverPairingException(
      'Failed while waiting for $stageName: $error',
    );
  }

  static String _describe(OuterMessage message) {
    if (message.hasPairingRequest()) return 'pairing_request';
    if (message.hasPairingRequestAck()) return 'pairing_request_ack';
    if (message.hasOptions()) return 'options';
    if (message.hasConfiguration()) return 'configuration';
    if (message.hasConfigurationAck()) return 'configuration_ack';
    if (message.hasSecret()) return 'secret';
    if (message.hasSecretAck()) return 'secret_ack';
    return 'unknown';
  }
}
