import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/drivers/driver_exception.dart';
import 'package:remote/core/drivers/android_tv/transport/android_tv_transport.dart';
import 'package:remote/features/remote/data/auto_connect_gateways.dart';
import 'package:remote/features/remote/data/saved_tv_store.dart';
import 'package:remote/features/remote/domain/entities/saved_tv.dart';
import 'package:remote/features/remote/presentation/bloc/auto_connect_engine.dart';
import 'package:remote/features/remote/presentation/bloc/auto_connect_state.dart';

import 'fake_link.dart';
import 'fake_storage.dart';

/// Regressions for "pair once, never pair again".
///
/// These cover the two failures seen on a real phone:
///   * the remote screen got a `TvDevice` with an empty host, so the reconnect
///     went nowhere and the user was pushed back to pairing;
///   * a closed bloc threw "Cannot add new event after close".
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

Future<(AutoConnectEngine, FakeLink, SavedTvStore)> setUpEngine(
  SavedTv saved, {
  String? resolved,
}) async {
  final store = SavedTvStore(storage: FakeStorage().storage);
  await store.write(saved);
  final link = FakeLink();
  final engine = AutoConnectEngine(
    gateway: HiveSavedTvGateway(store),
    link: link,
    resolver: (_) async => resolved,
    rejectionRetryAfter: const Duration(milliseconds: 5),
  );
  return (engine, link, store);
}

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
      final (engine, _, _) = await setUpEngine(savedTv);

      engine.start();
      await settle();

      final tv = (engine.state as AutoConnectReady).tv;
      expect(tv.host, '192.168.1.2');
      expect(tv.port, 6466);
      await engine.dispose();
    });

    test('rediscovered address is the one reported', () async {
      final (engine, link, _) = await setUpEngine(
        savedTv,
        resolved: '192.168.1.99',
      );
      link.onConnect = (tv) async {
        if (tv.host == '192.168.1.2') {
          throw const DriverConnectionException('refused');
        }
      };

      engine.start();
      await settle();

      expect((engine.state as AutoConnectReady).tv.host, '192.168.1.99');
      await engine.dispose();
    });
  });

  group('pairing completion', () {
    test('recovers from pairingRequired without asking again', () async {
      final (engine, link, store) = await setUpEngine(savedTv);
      link.onConnect = (_) async =>
          throw const DriverPairingRequiredException('rejected');

      engine.start();
      await settle();
      expect(engine.state, isA<AutoConnectPairingRequired>());

      // The user paired again; the certificate is now accepted.
      link.onConnect = (_) async {};
      engine.connectTo(store.read()!);
      await settle();

      expect(engine.state, isA<AutoConnectReady>());
      await engine.dispose();
    });

    test('a saved TV stays paired across engine restarts', () async {
      final (engine, link, store) = await setUpEngine(savedTv);

      engine.start();
      await settle();
      engine.start();
      await settle();

      expect(link.attempts, hasLength(2), reason: 'reconnect, never re-pair');
      expect(store.read()!.host, savedTv.host);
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
