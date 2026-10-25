import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../../../logger/app_logger.dart';
import '../../driver_exception.dart';
import '../transport/android_tv_transport.dart';
import 'android_tv_message_codec.dart';

/// Framing layer for Android TV Remote v2.
///
/// Owns the TLS transport and turns its byte stream into protobuf payloads and
/// back. It deliberately knows nothing about pairing or remote control message
/// semantics: those are added on top in later tasks.
///
/// Not a singleton: the pairing connection (6467) and the remote connection
/// (6466) each need their own transport, and the frame codec buffers bytes, so
/// sharing one instance would mix the two streams.
class AndroidTvProtocolHandler {
  AndroidTvProtocolHandler({
    required AndroidTvTransport transport,
    AndroidTvMessageCodec? codec,
  }) : _transport = transport,
       _codec = codec ?? AndroidTvMessageCodec();

  final AndroidTvTransport _transport;
  final AndroidTvMessageCodec _codec;

  final StreamController<Uint8List> _messageController =
      StreamController<Uint8List>.broadcast();

  StreamSubscription<Uint8List>? _transportSub;

  /// Connect to the TV at [host]:[port] and start decoding frames.
  Future<void> connect(String host, int port) async {
    AppLogger.d('[ProtocolHandler] connect() $host:$port');
    _codec.reset();
    await _transport.connect(host, port);
    _transportSub = _transport.incomingMessages.listen(
      _onData,
      onError: _onTransportError,
      cancelOnError: false,
    );
    AppLogger.d('[ProtocolHandler] transport connected, listener attached');
  }

  void _onData(Uint8List chunk) {
    final List<Uint8List> messages;
    try {
      messages = _codec.addChunk(chunk);
    } on FormatException catch (e, s) {
      AppLogger.e('[ProtocolHandler] corrupt frame stream', e, s);
      _codec.reset();
      if (!_messageController.isClosed) {
        _messageController.addError(
          DriverConnectionException(
            'Corrupt frame stream: ${e.message}',
            cause: e,
          ),
        );
      }
      return;
    }
    for (final message in messages) {
      if (!_messageController.isClosed) _messageController.add(message);
    }
  }

  void _onTransportError(Object error, StackTrace stackTrace) {
    AppLogger.e('[ProtocolHandler] transport error', error, stackTrace);
    if (!_messageController.isClosed) _messageController.addError(error);
  }

  /// Send one protobuf [message], framed with its varint length prefix.
  Future<void> sendMessage(List<int> message) async {
    await _transport.send(_codec.encodeFrame(message));
  }

  X509Certificate? get serverCertificate => _transport.serverCertificate;

  bool get isConnected => _transport.isConnected;

  /// Stream of complete, unframed protobuf payloads from the TV.
  Stream<Uint8List> get messages => _messageController.stream;

  Future<void> disconnect() async {
    await _transportSub?.cancel();
    _transportSub = null;
    _codec.reset();
    await _transport.disconnect();
  }

  /// Releases the message stream. Call once, when the app shuts the driver down.
  Future<void> dispose() async {
    await disconnect();
    await _messageController.close();
  }
}
