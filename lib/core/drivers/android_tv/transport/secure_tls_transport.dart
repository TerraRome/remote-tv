import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../../logger/app_logger.dart';
import '../../driver_exception.dart';
import 'android_tv_transport.dart';

/// TLS transport for the Android TV Remote v2 protocol.
///
/// Both ports (6466 remote, 6467 pairing) are protobuf-over-TLS with **mutual**
/// authentication: the TV rejects a client that presents no certificate
/// (`TLSV13_ALERT_CERTIFICATE_REQUIRED`). The TV's own certificate is
/// self-signed, so chain validation is intentionally skipped; the handshake
/// still happens and [serverCertificate] is available afterwards.
final class SecureTlsTransport implements AndroidTvTransport {
  SecureTlsTransport({
    required this.clientCertificatePem,
    required this.privateKeyPem,
    this.connectTimeout = const Duration(seconds: 5),
  });

  /// PEM client certificate (`CertificateManager.ensureCertificate`).
  final String clientCertificatePem;

  /// PEM private key (`CertificateManager.loadPrivateKey`).
  final String privateKeyPem;

  final Duration connectTimeout;

  SecureSocket? _socket;
  StreamSubscription<Uint8List>? _subscription;
  final _messageController = StreamController<Uint8List>.broadcast();

  /// Only set by [dispose]. A plain [disconnect] leaves the stream open so the
  /// transport can be reconnected; closing it there would make the next
  /// `_messageController.add` throw "Cannot add new event after close".
  bool _disposed = false;

  @override
  bool get isConnected => _socket != null;

  @override
  Uint8List? get serverCertificateDer => _socket?.peerCertificate?.der;

  @override
  Stream<Uint8List> get incomingMessages => _messageController.stream;

  @override
  Future<void> connect(String host, int port) async {
    if (_disposed) throw StateError('Transport disposed');
    await disconnect();

    final context = SecurityContext(withTrustedRoots: false)
      ..useCertificateChainBytes(utf8.encode(clientCertificatePem))
      ..usePrivateKeyBytes(utf8.encode(privateKeyPem));

    AppLogger.d('[TLS] connecting to $host:$port (mutual auth)');
    final SecureSocket socket;
    try {
      socket = await SecureSocket.connect(
        host,
        port,
        context: context,
        timeout: connectTimeout,
        // The TV's certificate is self-signed and pinned by the pairing
        // exchange, not by a CA. Never validate the chain.
        onBadCertificate: (_) => true,
      );
    } on SocketException catch (e) {
      throw DriverConnectionException(
        'TLS connect to $host:$port failed: ${e.message}',
        cause: e,
      );
    } on HandshakeException catch (e) {
      throw DriverConnectionException(
        'TLS handshake with $host:$port failed: ${e.message}',
        cause: e,
      );
    }

    _socket = socket;
    _subscription = socket.listen(
      (data) {
        if (!_messageController.isClosed) {
          _messageController.add(Uint8List.fromList(data));
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        AppLogger.e('[TLS] socket error', error, stackTrace);
        if (!_messageController.isClosed) {
          _messageController.addError(error, stackTrace);
        }
      },
      onDone: () {
        AppLogger.d('[TLS] peer closed the connection');
        _socket = null;
        // Do NOT close _messageController: the owner may reconnect this
        // transport, and a closed controller cannot be added to again.
        if (!_messageController.isClosed) {
          _messageController.addError(
            const DriverConnectionException('Connection closed by the TV'),
          );
        }
      },
      cancelOnError: false,
    );
    AppLogger.i('[TLS] connected to $host:$port');
  }

  @override
  Future<void> send(Uint8List data) async {
    final socket = _socket;
    if (socket == null) {
      throw const DriverConnectionException('Cannot send: not connected');
    }
    try {
      socket.add(data);
      await socket.flush();
    } on SocketException catch (e) {
      throw DriverConnectionException('Send failed: ${e.message}', cause: e);
    }
  }

  @override
  Future<void> disconnect() async {
    await _subscription?.cancel();
    _subscription = null;
    final socket = _socket;
    _socket = null;
    if (socket != null) {
      try {
        await socket.close();
      } on SocketException catch (e) {
        AppLogger.w('[TLS] close failed: ${e.message}');
      }
    }
  }

  /// Releases the byte stream. Call once, when the owner is done for good.
  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    await _messageController.close();
  }
}
