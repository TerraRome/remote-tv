import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/drivers/driver_exception.dart';
import 'package:remote/features/remote/data/auto_connect_gateways.dart';
import 'package:remote/features/remote/data/saved_tv_store.dart';
import 'package:remote/features/remote/domain/entities/saved_tv.dart';
import 'package:remote/features/remote/presentation/bloc/auto_connect_engine.dart';
import 'package:remote/features/remote/presentation/bloc/auto_connect_state.dart';

import 'fake_link.dart';
import 'fake_storage.dart';

const living = SavedTv(
  id: 'android-tv-c4-74-1e-be-b4-77',
  name: 'TV Ruang Tamu',
  host: '192.168.1.2',
  port: 6466,
  paired: true,
);
const bedroom = SavedTv(
  id: 'android-tv-20-72-a9-51-33-26',
  name: 'TV Kamar',
  host: '192.168.1.3',
  port: 6466,
  paired: true,
);

const refused = DriverConnectionException('refused');
const rejected = DriverPairingRequiredException('rejected');

Future<void> settle([int ms = 30]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  late SavedTvStore store;
  late FakeLink link;
  late AutoConnectEngine engine;
  late List<AutoConnectState> seen;
  late Future<String?> Function(String id) resolve;

  setUp(() {
    store = SavedTvStore(storage: FakeStorage().storage);
    link = FakeLink();
    resolve = (_) async => null;
    engine = AutoConnectEngine(
      gateway: HiveSavedTvGateway(store),
      link: link,
      resolver: (id) => resolve(id),
      backoff: const [Duration(milliseconds: 5), Duration(milliseconds: 10)],
      unreachableAfter: const Duration(milliseconds: 40),
      rejectionRetryAfter: const Duration(milliseconds: 5),
    );
    seen = [];
    engine.states.listen(seen.add);
  });

  tearDown(() => engine.dispose());

  List<Type> types() => [for (final state in seen) state.runtimeType];
  final connecting = const AutoConnectState.connecting(living).runtimeType;
  final ready = const AutoConnectState.ready(living).runtimeType;
  final unreachable = const AutoConnectState.unreachable(living).runtimeType;

  group('start', () {
    test('no saved TV: nothing to do', () async {
      engine.start();
      await settle();

      expect(engine.state, isA<AutoConnectNoSavedTv>());
      expect(link.attempts, isEmpty);
    });

    test('an unpaired record counts as none', () async {
      await store.write(living.copyWith(paired: false));
      engine.start();

      expect(engine.state, isA<AutoConnectNoSavedTv>());
    });

    test('the last used TV: connecting at once, then ready', () async {
      await store.write(bedroom);
      await store.write(living);

      engine.start();
      expect(engine.state, const AutoConnectState.connecting(living));
      await settle();

      expect(link.attempts, ['${living.id}@${living.host}']);
      expect(types(), [connecting, ready]);
    });
  });

  group('success', () {
    test('marks the TV as last used', () async {
      await store.write(bedroom);
      await store.write(living);

      engine.connectTo(bedroom);
      await settle();

      expect(store.read()!.id, bedroom.id);
      expect(store.read()!.lastConnectedAt, isNotNull);
    });

    test('a forgotten TV does not come back', () async {
      await store.write(living);
      final gate = Completer<void>();
      link.onConnect = (_) => gate.future;

      engine.connectTo(living);
      await store.remove(living.id);
      gate.complete();
      await settle();

      expect(store.readAll(), isEmpty);
    });
  });

  group('unreachable', () {
    test('after the first failure, and stays while retrying', () async {
      await store.write(living);
      link.onConnect = (_) async => throw refused;

      engine.connectTo(living);
      await settle(60);

      expect(types(), [connecting, unreachable]);
      expect(link.attempts.length, greaterThan(3), reason: 'keeps retrying');
    });

    test('a slow attempt is reported, and may still succeed', () async {
      await store.write(living);
      link.onConnect = (_) => settle(70);

      engine.connectTo(living);
      await settle(55);
      expect(engine.state, isA<AutoConnectUnreachable>());
      await settle(60);

      expect(engine.state, isA<AutoConnectReady>());
      expect(link.attempts, hasLength(1));
    });

    test('a new address is found, stored in place and used', () async {
      await store.write(living);
      await store.write(bedroom);
      resolve = (id) async {
        expect(id, living.id, reason: 'matched by stable id');
        return '192.168.1.9';
      };
      var hostsWhenTried = '';
      link.onConnect = (tv) async {
        hostsWhenTried = store.readAll().map((t) => t.host).join(',');
        if (tv.host == living.host) throw refused;
      };

      engine.connectTo(living);
      await settle();

      expect(hostsWhenTried, '192.168.1.3,192.168.1.9', reason: 'same order');
      expect((engine.state as AutoConnectReady).tv.host, '192.168.1.9');
      expect(store.read()!.host, '192.168.1.9');
    });

    test('the last wait repeats until success', () async {
      await store.write(living);
      var calls = 0;
      link.onConnect = (_) async {
        if (++calls < 6) throw refused;
      };

      engine.connectTo(living);
      await settle(120);

      expect(calls, 6);
      expect(engine.state, isA<AutoConnectReady>());
    });

    test('retry starts again from connecting', () async {
      await store.write(living);
      link.onConnect = (_) async => throw refused;
      engine.connectTo(living);
      await settle();

      link.onConnect = (_) async {};
      seen.clear();
      engine.retry();
      await settle();

      expect(types(), [connecting, ready]);
    });
  });

  group('rejection', () {
    test('once, then success: never shown', () async {
      await store.write(living);
      var calls = 0;
      link.onConnect = (_) async {
        if (++calls == 1) throw rejected;
      };

      engine.connectTo(living);
      await settle();

      expect(types(), [connecting, ready]);
    });

    test('twice: pairingRequired, loop ended, one rescan', () async {
      await store.write(living);
      var rescans = 0;
      resolve = (_) async {
        rescans++;
        return null;
      };
      link.onConnect = (_) async => throw rejected;

      engine.connectTo(living);
      await settle(80);

      expect(engine.state, isA<AutoConnectPairingRequired>());
      expect(link.attempts, hasLength(2));
      expect(rescans, 1);
    });

    test('but the TV moved: stored and tried there', () async {
      await store.write(living);
      resolve = (_) async => '192.168.1.9';
      link.onConnect = (tv) async {
        if (tv.host == living.host) throw rejected;
      };

      engine.connectTo(living);
      await settle();

      expect((engine.state as AutoConnectReady).tv.host, '192.168.1.9');
      expect(store.read()!.host, '192.168.1.9');
    });

    test('then an ordinary failure is only unreachable', () async {
      await store.write(living);
      var calls = 0;
      link.onConnect = (_) async => throw ++calls == 1 ? rejected : refused;

      engine.connectTo(living);
      await settle();

      expect(engine.state, isA<AutoConnectUnreachable>());
    });
  });

  group('switching and stopping', () {
    test('the old attempt never emits or writes', () async {
      await store.write(bedroom);
      await store.write(living);
      final gate = Completer<void>();
      link.onConnect = (tv) async {
        if (tv.id == living.id) await gate.future;
      };

      engine.connectTo(living);
      engine.connectTo(bedroom);
      await settle();
      seen.clear();
      gate.complete();
      await settle();

      expect(seen, isEmpty);
      expect(store.read()!.id, bedroom.id);
    });

    test('stop: no current TV, disconnected, no more attempts', () async {
      await store.write(living);
      link.onConnect = (_) async => throw refused;
      engine.connectTo(living);
      await settle();

      await engine.stop();
      final attempts = link.attempts.length;
      engine.retry();
      await engine.onResumed();
      await settle();

      expect(engine.state, isA<AutoConnectNoSavedTv>());
      expect(link.attempts, hasLength(attempts));
    });
  });

  group('drop, suspend, resume', () {
    setUp(() async {
      await store.write(living);
      engine.connectTo(living);
      await settle();
      seen.clear();
    });

    test('a drop reconnects from connecting', () async {
      link.drop();
      await settle();

      expect(types(), [connecting, ready]);
      expect(link.attempts, hasLength(2));
    });

    test('a drop while suspended reconnects on resume', () async {
      engine.suspend();
      link.drop();
      await settle();
      expect(link.attempts, hasLength(1));

      await engine.onResumed();
      await settle();

      expect(link.attempts, hasLength(2));
      expect(engine.state, isA<AutoConnectReady>());
    });

    test('suspend keeps a live connection, resume does nothing', () async {
      engine.suspend();
      await engine.onResumed();
      await settle();

      expect(seen, isEmpty);
      expect(link.isConnected, isTrue);
    });

    test('a stale connection is replaced on resume, once', () async {
      link.stale = true;

      await engine.onResumed();
      await settle();

      expect(types(), [connecting, ready]);
      expect(link.attempts, hasLength(2));
    });

    test('suspend stops the retries', () async {
      link.onConnect = (_) async => throw refused;
      link.drop();
      await settle();

      engine.suspend();
      final attempts = link.attempts.length;
      await settle();

      expect(link.attempts, hasLength(attempts));
    });
  });

  test('suspend mid-attempt ends it; resume starts a fresh one', () async {
    await store.write(living);
    final old = Completer<void>();
    link.onConnect = (_) => old.future;
    engine.connectTo(living);
    await settle(5);

    engine.suspend();
    expect(link.disconnects, 1);

    link.onConnect = (_) => Completer<void>().future;
    await engine.onResumed();
    expect(link.attempts, hasLength(2));
    seen.clear();
    // The manager fails a cancelled attempt.
    old.completeError(const DriverConnectionException('cancelled'));
    await settle(5);

    expect(seen, isEmpty);
  });

  test('connectTo while suspended waits for resume', () async {
    await store.write(living);
    engine.suspend();
    engine.connectTo(living);
    await settle();
    expect(link.attempts, isEmpty);

    await engine.onResumed();
    await settle();

    expect(engine.state, isA<AutoConnectReady>());
  });
}
