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

  // Single-subscription, so an error or close that beats the owner's listen()
  // is buffered. One per connection.
  var _messageController = StreamController<Uint8List>();
  Future<void> _sendQueue = Future.value();
  bool _disposed = false;

  @override
  bool get isConnected => _socket != null;

  @override
  Uint8List? get serverCertificateDer => _socket?.peerCertificate?.der;

  /// Messages of the current connection; subscribe after [connect]. Done means
  /// the TV closed it.
  @override
  Stream<Uint8List> get incomingMessages => _messageController.stream;

  @override
  Future<void> connect(String host, int port) async {
    if (_disposed) throw StateError('Transport disposed');
    await disconnect();
    unawaited(_messageController.close());
    final messages = _messageController = StreamController<Uint8List>();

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
    } on TlsException catch (e) {
      throw tlsError(e, 'TLS handshake with $host:$port failed');
    }

    _socket = socket;
    socket.done.ignore(); // send() reports write failures
    _subscription = socket.listen(
      (data) {
        if (!messages.isClosed) messages.add(Uint8List.fromList(data));
      },
      onError: (Object error, StackTrace stackTrace) {
        AppLogger.e('[TLS] socket error', error, stackTrace);
        if (messages.isClosed) return;
        messages.addError(
          error is TlsException
              ? tlsError(error, 'TLS error')
              : DriverConnectionException(
                  'Socket error: $error',
                  cause: error is Exception ? error : null,
                ),
          stackTrace,
        );
      },
      onDone: () {
        AppLogger.d('[TLS] peer closed the connection');
        _socket = null;
        socket.destroy();
        unawaited(messages.close());
      },
      cancelOnError: false,
    );
    AppLogger.i('[TLS] connected to $host:$port');
  }

  /// A TV that refuses our client certificate says so with a TLS alert; any
  /// other TLS failure is an ordinary connection problem. Public for its test.
  static DriverException tlsError(TlsException error, String context) {
    final rejected = RegExp(
      r'ALERT_\w*(CERTIFICATE|UNKNOWN_CA|ACCESS_DENIED)',
    ).hasMatch('$error');
    return rejected
        ? DriverPairingRequiredException('$context: $error', cause: error)
        : DriverConnectionException('$context: $error', cause: error);
  }

  @override
  Future<void> send(Uint8List data) {
    // The socket rejects add() while a flush is running, so sends take turns.
    final sent = _sendQueue.then((_) => _write(data));
    _sendQueue = sent.catchError((Object _) {});
    return sent;
  }

  Future<void> _write(Uint8List data) async {
    final socket = _socket;
    if (socket == null) {
      throw const DriverConnectionException('Cannot send: not connected');
    }
    try {
      socket.add(data);
      // A socket destroyed mid-flush never completes it.
      await socket.flush().timeout(connectTimeout);
    } catch (e) {
      throw DriverConnectionException(
        'Send failed: $e',
        cause: e is Exception ? e : null,
      );
    }
  }

  @override
  Future<void> disconnect() async {
    await _subscription?.cancel();
    _subscription = null;
    // Not close(): that waits on a dead network and throws during a flush.
    _socket?.destroy();
    _socket = null;
  }

  /// Releases the byte stream. Call once, when the owner is done for good.
  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    // Not awaited: it never completes if nobody listened.
    unawaited(_messageController.close());
  }
}
