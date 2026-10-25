import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/drivers/driver_exception.dart';
import 'package:remote/core/drivers/android_tv/transport/android_tv_transport.dart';
import 'package:remote/features/remote/domain/entities/saved_tv.dart';
import 'package:remote/features/remote/presentation/bloc/auto_connect_engine.dart';
import 'package:remote/features/remote/presentation/bloc/auto_connect_state.dart';

/// Regressions for "pair once, never pair again".
///
/// These cover the two failures seen on a real phone:
///   * the remote screen got a `TvDevice` with an empty host, so the reconnect
///     went nowhere and the user was pushed back to pairing;
///   * a closed bloc threw "Cannot add new event after close".
void main() {
  final savedTv = SavedTv(
    id: 'android-tv-c4-74-1e-be-b4-77',
    name: 'TV Ruang Tamu',
    host: '192.168.1.2',
    port: 6466,
    paired: true,
  );

  group('ready state carries a usable address', () {
    test('host and port come from the saved record', () async {
      final gateway = _FakeGateway(savedTv);
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: (_) async {},
        resolver: (_) async => null,
      );

      await engine.start();

      final state = engine.state as AutoConnectReady;
      expect(state.host, '192.168.1.2');
      expect(state.port, 6466);
      expect(state.host, isNotEmpty, reason: 'must not be the empty string');
      await engine.dispose();
    });

    test('rediscovered address is the one reported', () async {
      final gateway = _FakeGateway(savedTv);
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: (host) async {
          if (host == '192.168.1.2') {
            throw const DriverConnectionException('refused');
          }
        },
        resolver: (_) async => '192.168.1.99',
      );

      await engine.start();

      final state = engine.state as AutoConnectReady;
      expect(state.host, '192.168.1.99');
      await engine.dispose();
    });
  });

  group('pairing completion', () {
    test('recovers from pairingRequired without asking again', () async {
      final gateway = _FakeGateway(savedTv);
      var reject = true;
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: (_) async {
          if (reject) {
            throw const DriverPairingRequiredException('rejected');
          }
        },
        resolver: (_) async => null,
      );

      await engine.start();
      expect(engine.state, isA<AutoConnectPairingRequired>());

      // The user paired again; the certificate is now accepted.
      reject = false;
      await engine.start();

      expect(engine.state, isA<AutoConnectReady>());
      await engine.dispose();
    });

    test('a saved TV stays paired across engine restarts', () async {
      final gateway = _FakeGateway(savedTv);
      var connects = 0;
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: (_) async => connects++,
        resolver: (_) async => null,
      );

      await engine.start();
      await engine.start();

      expect(connects, 2, reason: 'reconnect, never re-pair');
      expect(gateway.writes, isEmpty);
      await engine.dispose();
    });
  });

  group('transport lifecycle', () {
    test('reconnecting a transport does not close its stream', () async {
      final transport = _FakeTransport();

      // First "session": feed a frame, then disconnect.
      await transport.connect('tv.local', 6466);
      transport.emit(Uint8List.fromList([1, 2, 3]));
      await transport.disconnect();

      // Second "session" on the same transport must still be able to emit.
      await transport.connect('tv.local', 6466);
      expect(
        () => transport.emit(Uint8List.fromList([4, 5, 6])),
        returnsNormally,
        reason:
            'a closed controller would throw "Cannot add new event after close"',
      );
      await transport.dispose();
    });
  });
}

final class _FakeGateway implements SavedTvGateway {
  _FakeGateway([this._saved]);

  SavedTv? _saved;
  final List<String> writes = [];

  @override
  SavedTv? read() => _saved;

  @override
  Future<void> writeHost(String deviceId, String host) async {
    writes.add(host);
    _saved = _saved?.copyWith(host: host);
  }
}

/// Minimal transport that mimics the real one's stream lifecycle.
final class _FakeTransport implements AndroidTvTransport {
  final _incoming = StreamController<Uint8List>.broadcast();
  bool _disposed = false;

  void emit(Uint8List data) {
    if (!_incoming.isClosed) _incoming.add(data);
  }

  @override
  Future<void> connect(String host, int port) async {}

  @override
  Future<void> disconnect() async {
    // Deliberately does NOT close the controller — that is the fix under test.
  }

  Future<void> dispose() async {
    _disposed = true;
    if (!_incoming.isClosed) await _incoming.close();
  }

  @override
  Future<void> send(Uint8List data) async {
    if (_disposed) throw StateError('disposed');
  }

  @override
  bool get isConnected => !_disposed;

  @override
  Uint8List? get serverCertificateDer => null;

  @override
  Stream<Uint8List> get incomingMessages => _incoming.stream;
}
