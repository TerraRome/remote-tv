import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/drivers/driver_exception.dart';
import 'package:remote/features/remote/domain/entities/saved_tv.dart';
import 'package:remote/features/remote/presentation/bloc/auto_connect_engine.dart';
import 'package:remote/features/remote/presentation/bloc/auto_connect_state.dart';

/// Fakes are deliberately dumb: they record calls and replay a scripted result,
/// so the engine's decision tree is what is under test.
void main() {
  final savedTv = SavedTv(
    id: 'android-tv-c4-74-1e-be-b4-77',
    name: 'TV Ruang Tamu',
    host: '192.168.1.2',
    port: 6466,
    paired: true,
  );

  group('start', () {
    test('no saved TV goes straight to discovery', () async {
      final gateway = _FakeGateway();
      final connector = _FakeConnector();
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: connector.connect,
        resolver: (_) async => null,
      );

      await engine.start();

      expect(engine.state, isA<AutoConnectNoSavedTv>());
      expect(connector.hosts, isEmpty, reason: 'never tries to connect');
      await engine.dispose();
    });

    test('saved TV connects with the stored host, no pairing', () async {
      final gateway = _FakeGateway(savedTv);
      final connector = _FakeConnector();
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: connector.connect,
        resolver: (_) async => fail('must not rescan when the host works'),
      );

      await engine.start();

      expect(connector.hosts, ['192.168.1.2']);
      expect(engine.state, isA<AutoConnectReady>());
      expect((engine.state as AutoConnectReady).tvName, 'TV Ruang Tamu');
      expect(gateway.writes, isEmpty, reason: 'host unchanged');
      await engine.dispose();
    });

    test('emits connecting before ready', () async {
      final gateway = _FakeGateway(savedTv);
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: _FakeConnector().connect,
        resolver: (_) async => null,
      );
      final seen = <AutoConnectState>[];
      final sub = engine.states.listen(seen.add);

      await engine.start();
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(seen.first, isA<AutoConnectConnecting>());
      expect(seen.last, isA<AutoConnectReady>());
      await engine.dispose();
    });

    test('stale host -> rediscovery -> new host is persisted', () async {
      final gateway = _FakeGateway(savedTv);
      final connector = _FakeConnector(failHosts: {'192.168.1.2'});
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: connector.connect,
        resolver: (id) async {
          expect(id, savedTv.id, reason: 'matched by stable id, not host');
          return '192.168.1.9';
        },
      );

      await engine.start();

      expect(connector.hosts, ['192.168.1.2', '192.168.1.9']);
      expect(engine.state, isA<AutoConnectReady>());
      expect(gateway.writes, {'192.168.1.9'});
      await engine.dispose();
    });

    test('host still failing after rediscovery reports not found', () async {
      final gateway = _FakeGateway(savedTv);
      final connector = _FakeConnector(
        failHosts: {'192.168.1.2', '192.168.1.9'},
      );
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: connector.connect,
        resolver: (_) async => '192.168.1.9',
      );

      await engine.start();

      final state = engine.state;
      expect(state, isA<AutoConnectFailed>());
      expect((state as AutoConnectFailed).tvNotFound, isFalse);
      expect(state.reason, contains('TV Ruang Tamu'));
      await engine.dispose();
    });

    test('TV gone from the network reports tvNotFound', () async {
      final gateway = _FakeGateway(savedTv);
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: _FakeConnector(failHosts: {'192.168.1.2'}).connect,
        resolver: (_) async => null,
      );

      await engine.start();

      expect(engine.state, isA<AutoConnectFailed>());
      expect((engine.state as AutoConnectFailed).tvNotFound, isTrue);
      await engine.dispose();
    });

    test('rejected certificate asks for pairing, without rescanning', () async {
      final gateway = _FakeGateway(savedTv);
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: (_) async => throw const DriverPairingRequiredException(
          'The TV closed the connection',
        ),
        resolver: (_) async =>
            fail('must not rescan when identity is rejected'),
      );

      await engine.start();

      expect(engine.state, isA<AutoConnectPairingRequired>());
      final state = engine.state as AutoConnectPairingRequired;
      expect(state.tvId, savedTv.id);
      expect(state.reason, contains('closed the connection'));
      await engine.dispose();
    });

    test('unpaired record is treated as no saved TV', () async {
      final gateway = _FakeGateway(savedTv.copyWith(paired: false));
      final connector = _FakeConnector();
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: connector.connect,
        resolver: (_) async => null,
      );

      await engine.start();

      expect(engine.state, isA<AutoConnectNoSavedTv>());
      expect(connector.hosts, isEmpty);
      await engine.dispose();
    });
  });

  group('reconnectAfterDrop', () {
    test('succeeds on the first retry after a drop', () async {
      final gateway = _FakeGateway(savedTv);
      final connector = _FakeConnector();
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: connector.connect,
        resolver: (_) async => null,
        backoff: const [Duration.zero, Duration.zero, Duration.zero],
      );

      final ok = await engine.reconnectAfterDrop();

      expect(ok, isTrue);
      expect(connector.hosts, ['192.168.1.2']);
      expect(engine.state, isA<AutoConnectReady>());
      await engine.dispose();
    });

    test('stops after three attempts and reports failure', () async {
      final gateway = _FakeGateway(savedTv);
      final connector = _FakeConnector(failHosts: {'192.168.1.2'});
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: connector.connect,
        resolver: (_) async => null,
        backoff: const [Duration.zero, Duration.zero, Duration.zero],
      );

      final ok = await engine.reconnectAfterDrop();

      expect(ok, isFalse);
      expect(connector.hosts, hasLength(3), reason: 'exactly maxAttempts');
      expect(engine.state, isA<AutoConnectFailed>());
      await engine.dispose();
    });

    test('reports each attempt so the UI can count down', () async {
      final gateway = _FakeGateway(savedTv);
      final connector = _FakeConnector(failHosts: {'192.168.1.2'});
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: connector.connect,
        resolver: (_) async => null,
        backoff: const [Duration.zero, Duration.zero],
      );
      final attempts = <int>[];
      final sub = engine.states.listen((s) {
        if (s is AutoConnectReconnecting) attempts.add(s.attempt);
      });

      await engine.reconnectAfterDrop();
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(attempts, [1, 2]);
      await engine.dispose();
    });

    test('does nothing while the app is in the background', () async {
      final gateway = _FakeGateway(savedTv);
      final connector = _FakeConnector();
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: connector.connect,
        resolver: (_) async => null,
        backoff: const [Duration.zero],
      );
      engine.suspend();

      final ok = await engine.reconnectAfterDrop();

      expect(ok, isFalse);
      expect(connector.hosts, isEmpty, reason: 'no loop in the background');
      await engine.dispose();
    });

    test('pairing rejection stops the retry loop immediately', () async {
      final gateway = _FakeGateway(savedTv);
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: (_) async =>
            throw const DriverPairingRequiredException('nope'),
        resolver: (_) async => null,
        backoff: const [Duration.zero, Duration.zero, Duration.zero],
      );

      final ok = await engine.reconnectAfterDrop();

      expect(ok, isFalse);
      expect(engine.state, isA<AutoConnectPairingRequired>());
      await engine.dispose();
    });
  });

  group('onResumed', () {
    test('reconnects when not already ready', () async {
      final gateway = _FakeGateway(savedTv);
      final connector = _FakeConnector();
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: connector.connect,
        resolver: (_) async => null,
      );

      await engine.onResumed();

      expect(connector.hosts, ['192.168.1.2']);
      expect(engine.state, isA<AutoConnectReady>());
      await engine.dispose();
    });

    test('does not reconnect when already ready', () async {
      final gateway = _FakeGateway(savedTv);
      final connector = _FakeConnector();
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: connector.connect,
        resolver: (_) async => null,
      );
      await engine.start();
      final callsAfterStart = connector.hosts.length;

      await engine.onResumed();

      expect(connector.hosts, hasLength(callsAfterStart));
      await engine.dispose();
    });

    test('does not fight a pairingRequired state', () async {
      final gateway = _FakeGateway(savedTv);
      var calls = 0;
      final engine = AutoConnectEngine(
        gateway: gateway,
        connector: (_) async {
          calls++;
          throw const DriverPairingRequiredException('rejected');
        },
        resolver: (_) async => null,
      );
      await engine.start();
      expect(calls, 1);

      await engine.onResumed();

      expect(calls, 1, reason: 'pairing is the user\'s decision');
      await engine.dispose();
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

final class _FakeConnector {
  _FakeConnector({this.failHosts = const {}});

  final Set<String> failHosts;
  final List<String> hosts = [];

  Future<void> connect(String host) async {
    hosts.add(host);
    if (failHosts.contains(host)) {
      throw const DriverConnectionException('connection refused');
    }
  }
}
