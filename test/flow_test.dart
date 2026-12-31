import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote/app/bootstrap/app_bootstrap.dart';
import 'package:remote/core/discovery/providers/manual/manual_discovery_provider.dart';
import 'package:remote/core/drivers/android_tv/transport/tv_mac_probe.dart';
import 'package:remote/core/drivers/driver_exception.dart';
import 'package:remote/core/drivers/models/driver_pairing_session.dart';
import 'package:remote/core/enums/connection_state.dart';
import 'package:remote/core/enums/remote_command.dart';
import 'package:remote/di/injection.dart';
import 'package:remote/features/discovery/data/mappers/driver_device_mapper.dart';
import 'package:remote/features/discovery/domain/entities/tv_device.dart';
import 'package:remote/features/discovery/domain/repositories/discovery_repository.dart';
import 'package:remote/features/discovery/domain/use_cases/watch_discovered_tvs.dart';
import 'package:remote/features/discovery/presentation/bloc/discovery_bloc.dart';
import 'package:remote/features/discovery/presentation/pages/discovery_page.dart';
import 'package:remote/features/pairing/domain/repositories/connection_repository.dart';
import 'package:remote/features/pairing/presentation/bloc/pairing_bloc.dart';
import 'package:remote/features/pairing/presentation/bloc/pairing_event.dart';
import 'package:remote/features/pairing/presentation/pages/pairing_page.dart';
import 'package:remote/features/remote/data/auto_connect_gateways.dart';
import 'package:remote/features/remote/data/known_tv_resolver.dart';
import 'package:remote/features/remote/data/saved_tv_store.dart';
import 'package:remote/features/remote/domain/entities/saved_tv.dart';
import 'package:remote/features/remote/domain/repositories/remote_repository.dart';
import 'package:remote/features/remote/domain/use_cases/forget_tv.dart';
import 'package:remote/features/remote/presentation/bloc/auto_connect_engine.dart';
import 'package:remote/features/remote/presentation/bloc/auto_connect_state.dart';
import 'package:remote/features/remote/presentation/bloc/remote_bloc.dart';
import 'package:remote/features/remote/presentation/pages/remote_page.dart';
import 'package:remote/features/remote/presentation/widgets/remote_round_button.dart';

import 'fake_link.dart';
import 'fake_storage.dart';

/// The real router, pages, blocs, engine, store and resolver; only the network
/// is faked.
const living = SavedTv(
  id: 'android-tv-c4-74-1e-be-b4-77',
  name: 'TV Ruang Tamu',
  host: '10.0.0.1',
  port: 6466,
  paired: true,
);
const bedroom = SavedTv(
  id: 'android-tv-20-72-a9-51-33-26',
  name: 'TV Kamar',
  host: '10.0.0.2',
  port: 6466,
  paired: true,
);
const stranger = TvDevice(
  id: 'android-tv-aa-bb-cc-dd-ee-ff',
  name: 'TV Baru',
  ipAddress: '10.0.0.7',
  port: 6466,
  deviceType: 'android_tv',
);

const refused = DriverConnectionException('refused');
const rejected = DriverPairingRequiredException('rejected');

final class Probe implements TvMacProbe {
  Completer<void>? gate;

  @override
  Future<String?> read(String host) async {
    await gate?.future;
    return null;
  }
}

final class Scans implements DiscoveryRepository {
  StreamController<TvDevice>? scan;

  @override
  Stream<TvDevice> watchDevices() => (scan = StreamController()).stream;

  @override
  Future<List<TvDevice>> getDevices() async => const [];

  @override
  Future<void> stopDiscovery() async => unawaited(scan?.close());
}

final class Pairing implements ConnectionRepository {
  Exception? startError;
  Completer<void>? submitGate;

  @override
  Future<DriverPairingSession> startPairing(TvDevice device) async {
    if (startError != null) throw startError!;
    return DriverPairingSession(
      deviceId: device.id,
      sessionId: 's',
      pin: null,
      isPaired: false,
      createdAt: DateTime.now(),
      expiresAt: DateTime.now().add(const Duration(seconds: 60)),
    );
  }

  @override
  Future<bool> submitPin(String sessionId, String pin) async {
    await submitGate?.future;
    return true;
  }

  @override
  Stream<TvConnectionState> watchConnectionState(String deviceId) =>
      const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class Keys implements RemoteRepository {
  @override
  Future<void> sendCommand(RemoteCommand command) async {}
}

late Pairing pairing;
late SavedTvStore store;
late FakeLink link;
late Probe probe;
late Scans scans;
late AutoConnectEngine engine;

Future<void> arrange(List<SavedTv> saved) async {
  await getIt.reset();
  final fake = FakeStorage();
  store = SavedTvStore(storage: fake.storage);
  // The last one written is the last used.
  for (final tv in saved.reversed) {
    await store.write(tv);
  }
  link = FakeLink();
  pairing = Pairing();
  probe = Probe();
  scans = Scans();
  engine = AutoConnectEngine(
    gateway: HiveSavedTvGateway(store),
    link: link,
    resolver: (_) async => null,
  );
  final resolver = KnownTvResolver(store, fake.certificates, probe);
  final forget = ForgetTv(store, fake.certificates);
  getIt.registerSingleton<AutoConnectEngine>(engine);
  getIt.registerFactory<DiscoveryBloc>(
    () => DiscoveryBloc(
      WatchDiscoveredTvs(scans),
      ManualDiscoveryProvider(),
      DriverDeviceMapper(),
      resolver,
      store,
      engine,
    ),
  );
  getIt.registerFactory<RemoteBloc>(
    () => RemoteBloc(engine, Keys(), forget.call),
  );
  getIt.registerFactory<PairingBloc>(() => PairingBloc(pairing, store, engine));
}

extension on WidgetTester {
  /// Long enough for transitions; pumpAndSettle never ends under a spinner.
  Future<void> settle() async {
    for (var i = 0; i < 4; i++) {
      // Cancelling a finished stream returns a root zone future, which only
      // completes outside the fake clock.
      await runAsync(() async {});
      await pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> open() async {
    engine.start();
    await pumpWidget(const AppBootstrap());
    await settle();
  }

  Future<void> click(Finder finder) async {
    await tap(finder);
    await settle();
  }

  /// Picks an entry of the menu on the remote.
  Future<void> choose(String entry) async {
    await click(find.byTooltip('Menu'));
    await click(find.widgetWithText(PopupMenuItem<VoidCallback>, entry));
  }

  Future<void> systemBack() async {
    await binding.handlePopRoute();
    await settle();
  }

  Future<void> lifecycle(AppLifecycleState state) async {
    binding.handleAppLifecycleStateChanged(state);
    await settle();
  }

  Future<void> close() async {
    await pumpWidget(const SizedBox());
    engine.suspend();
    await settle();
  }
}

final connecting = find.text('Menyambungkan...');
final unreachable = find.text('TV tidak terjangkau');
final refusedText = find.text('TV menolak sambungan tersimpan');

void main() {
  testWidgets('tapping a saved TV that is not the last used connects to it', (
    tester,
  ) async {
    await arrange([living, bedroom]);
    await tester.open();

    await tester.choose('Ganti TV');
    await tester.click(find.text('TV Kamar'));

    expect(link.attempts.last, '${bedroom.id}@${bedroom.host}');
    expect(find.byType(RemotePage), findsOneWidget);
    expect(find.text('TV Kamar'), findsOneWidget);
    expect(find.byType(PairingPage), findsNothing);
    await tester.close();
  });

  testWidgets('an unknown TV opens pairing, then connects', (tester) async {
    await arrange([]);
    await tester.open();
    expect(find.byType(DiscoveryPage), findsOneWidget);

    scans.scan!.add(stranger);
    await tester.settle();
    await tester.click(find.text('TV Baru'));
    expect(find.byType(PairingPage), findsOneWidget);

    tester
        .element(find.byType(Scaffold).last)
        .read<PairingBloc>()
        .add(const ConfirmPin('A1B2C3'));
    await tester.settle();

    expect(find.byType(RemotePage), findsOneWidget);
    expect(link.attempts, ['${stranger.id}@${stranger.ipAddress}']);
    expect(store.read()!.name, 'TV Baru');
    await tester.close();
  });

  testWidgets('a refused pairing shows the reason only', (tester) async {
    await arrange([]);
    await tester.open();
    pairing.startError = const DriverPairingException('TV lain di alamat ini');
    scans.scan!.add(stranger);
    await tester.settle();
    await tester.click(find.text('TV Baru'));

    expect(find.text('TV lain di alamat ini'), findsOneWidget);
    expect(find.textContaining('Exception'), findsNothing);
    await tester.close();
  });

  testWidgets('back while the code is verified still connects', (tester) async {
    await arrange([]);
    await tester.open();
    scans.scan!.add(stranger);
    await tester.settle();
    await tester.click(find.text('TV Baru'));
    final gate = pairing.submitGate = Completer<void>();
    tester
        .element(find.byType(Scaffold).last)
        .read<PairingBloc>()
        .add(const ConfirmPin('A1B2C3'));
    await tester.pump();

    await tester.systemBack();
    expect(find.byType(PairingPage), findsNothing);
    gate.complete();
    await tester.settle();

    expect(link.attempts, ['${stranger.id}@${stranger.ipAddress}']);
    expect(tester.takeException(), isNull);
    await tester.close();
  });

  Future<void> typeIp(WidgetTester tester, String ip) async {
    await tester.click(find.byTooltip('Add TV by IP'));
    await tester.enterText(find.byType(TextField), ip);
    await tester.pump();
    await tester.click(find.text('Connect'));
  }

  testWidgets('the typed address of a saved TV connects', (tester) async {
    await arrange([living]);
    await tester.open();
    await tester.choose('Ganti TV');
    link.attempts.clear();

    await typeIp(tester, living.host);

    expect(find.byType(RemotePage), findsOneWidget);
    expect(find.byType(PairingPage), findsNothing);
    expect(engine.state, isA<AutoConnectReady>());
    expect(store.read()!.name, living.name);
    await tester.close();
  });

  testWidgets('a typed unknown address opens pairing', (tester) async {
    await arrange([living]);
    await tester.open();
    await tester.choose('Ganti TV');

    await typeIp(tester, '10.0.0.50');

    expect(find.byType(PairingPage), findsOneWidget);
    await tester.close();
  });

  testWidgets('a slow identification ignores further taps', (tester) async {
    await arrange([]);
    await tester.open();
    scans.scan!.add(stranger);
    await tester.settle();
    probe.gate = Completer<void>();

    await tester.click(find.text('TV Baru'));
    await tester.click(find.text('TV Baru'));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    probe.gate!.complete();
    await tester.settle();

    expect(find.byType(PairingPage), findsOneWidget);
    await tester.systemBack();
    expect(find.byType(PairingPage), findsNothing);
    await tester.close();
  });

  testWidgets('leaving the list during identification goes nowhere', (
    tester,
  ) async {
    await arrange([living]);
    await tester.open();
    await tester.choose('Ganti TV');
    scans.scan!.add(stranger);
    await tester.settle();
    probe.gate = Completer<void>();

    await tester.click(find.text('TV Baru'));
    await tester.systemBack();
    probe.gate!.complete();
    await tester.settle();

    expect(find.byType(RemotePage), findsOneWidget);
    expect(find.byType(PairingPage), findsNothing);
    await tester.close();
  });

  testWidgets('app start shows the remote and connecting at once', (
    tester,
  ) async {
    await arrange([living]);
    final gate = Completer<void>();
    link.onConnect = (_) => gate.future;
    engine.start();

    await tester.pumpWidget(const AppBootstrap());

    expect(find.byType(RemotePage), findsOneWidget);
    expect(connecting, findsOneWidget);
    expect(find.text(living.name), findsOneWidget);
    expect(
      tester
          .widgetList<RemoteRoundButton>(find.byType(RemoteRoundButton))
          .every((button) => button.onPressed == null),
      isTrue,
    );
    gate.complete();
    await tester.settle();
    expect(connecting, findsNothing);
    await tester.close();
  });

  testWidgets('unreachable: retry works, switching TV then back returns', (
    tester,
  ) async {
    await arrange([living]);
    link.onConnect = (_) async => throw refused;
    await tester.open();

    expect(unreachable, findsOneWidget);
    expect(find.text('Coba lagi'), findsOneWidget);
    await tester.click(find.text('Ganti TV'));
    expect(find.byType(DiscoveryPage), findsOneWidget);
    await tester.systemBack();
    expect(find.byType(DiscoveryPage), findsNothing);
    expect(unreachable, findsOneWidget);

    link.onConnect = (_) async {};
    await tester.click(find.text('Coba lagi'));

    expect(unreachable, findsNothing);
    expect(engine.state, isA<AutoConnectReady>());
    await tester.close();
  });

  testWidgets('back on the remote leaves the app, not to the TV list', (
    tester,
  ) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call.method);
        return null;
      },
    );
    await arrange([living]);
    await tester.open();
    expect(find.byIcon(Icons.arrow_back), findsOneWidget, reason: 'TV key');

    await tester.systemBack();

    expect(find.byType(DiscoveryPage), findsNothing);
    expect(calls, contains('SystemNavigator.pop'));
    await tester.close();
  });

  testWidgets('rejected twice: pairing only when pressed', (tester) async {
    await arrange([living]);
    link.onConnect = (_) async => throw rejected;
    await tester.open();
    await tester.pump(const Duration(seconds: 2));

    expect(refusedText, findsOneWidget);
    expect(find.byType(PairingPage), findsNothing);
    await tester.click(find.text('Pairing ulang'));

    expect(find.byType(PairingPage), findsOneWidget);
    await tester.systemBack();
    expect(refusedText, findsOneWidget);
    await tester.close();
  });

  testWidgets('one rejection followed by success never shows it', (
    tester,
  ) async {
    await arrange([living]);
    var calls = 0;
    link.onConnect = (_) async {
      if (++calls == 1) throw rejected;
    };
    final seen = <AutoConnectState>[];
    final sub = engine.states.listen(seen.add);
    await tester.open();
    await tester.pump(const Duration(seconds: 2));
    await tester.settle();

    expect(engine.state, isA<AutoConnectReady>());
    expect(seen.whereType<AutoConnectPairingRequired>(), isEmpty);
    expect(refusedText, findsNothing);
    unawaited(sub.cancel());
    await tester.close();
  });

  testWidgets('drop, drop while suspended and stale on resume reconnect', (
    tester,
  ) async {
    await arrange([living]);
    await tester.open();
    expect(link.attempts, hasLength(1));

    link.drop();
    await tester.settle();
    expect(link.attempts, hasLength(2));

    // The notification shade: nothing stops.
    await tester.lifecycle(AppLifecycleState.inactive);
    link.drop();
    await tester.settle();
    expect(link.attempts, hasLength(3));

    await tester.lifecycle(AppLifecycleState.paused);
    link.drop();
    await tester.settle();
    expect(link.attempts, hasLength(3));
    await tester.lifecycle(AppLifecycleState.resumed);
    expect(link.attempts, hasLength(4));

    link.stale = true;
    await tester.lifecycle(AppLifecycleState.resumed);
    expect(link.attempts, hasLength(5));
    expect(engine.state, isA<AutoConnectReady>());
    await tester.close();
  });

  testWidgets('switching TVs mid-attempt: the old one never shows', (
    tester,
  ) async {
    await arrange([living, bedroom]);
    final gate = Completer<void>();
    link.onConnect = (tv) async {
      if (tv.id == living.id) await gate.future;
    };
    await tester.open();
    await tester.choose('Ganti TV');
    await tester.click(find.text('TV Kamar'));
    final seen = <AutoConnectState>[];
    final sub = engine.states.listen(seen.add);

    gate.complete();
    await tester.settle();

    expect(seen, isEmpty);
    expect(find.text('TV Kamar'), findsOneWidget);
    expect(store.read()!.id, bedroom.id);
    unawaited(sub.cancel());
    await tester.close();
  });

  testWidgets('a TV forgotten during an attempt stays forgotten', (
    tester,
  ) async {
    await arrange([living]);
    final gate = Completer<void>();
    link.onConnect = (_) => gate.future;
    await tester.open();

    await tester.choose('Lupakan TV');
    await tester.click(find.text('Lupakan'));
    expect(find.byType(DiscoveryPage), findsOneWidget);
    gate.complete();
    await tester.settle();

    expect(store.readAll(), isEmpty);
    expect(engine.state, isA<AutoConnectNoSavedTv>());
    expect(find.text(living.name), findsNothing);
    await tester.close();
  });

  final statuses = <String, Future<void> Function(SavedTv)>{
    'connected': (_) async {},
    'connecting': (_) => Completer<void>().future,
    'unreachable': (_) async => throw refused,
    'rejected': (_) async => throw rejected,
  };
  for (final entry in statuses.entries) {
    testWidgets('the menu switches TV while ${entry.key}', (tester) async {
      await arrange([living]);
      link.onConnect = entry.value;
      await tester.open();
      await tester.pump(const Duration(seconds: 2));

      await tester.click(find.byTooltip('Menu'));
      expect(find.text('Lupakan TV'), findsOneWidget);
      await tester.click(
        find.widgetWithText(PopupMenuItem<VoidCallback>, 'Ganti TV'),
      );

      expect(find.byType(DiscoveryPage), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(store.read()!.id, living.id);
      await tester.close();
    });
  }

  testWidgets('the old TV reconnecting does not close the search', (
    tester,
  ) async {
    await arrange([living]);
    link.onConnect = (_) async => throw refused;
    await tester.open();
    await tester.choose('Ganti TV');

    link.onConnect = (_) async {};
    await tester.pump(const Duration(seconds: 3));
    await tester.settle();
    expect(engine.state, isA<AutoConnectReady>());
    expect(find.byType(DiscoveryPage), findsOneWidget);
    link.drop();
    await tester.settle();
    expect(find.byType(DiscoveryPage), findsOneWidget);

    await tester.systemBack();
    expect(find.byType(DiscoveryPage), findsNothing);
    expect(find.text(living.name), findsOneWidget);
    expect((engine.state as AutoConnectReady).tv.id, living.id);
    await tester.close();
  });

  testWidgets('a new TV is paired once; both stay, the last used opens', (
    tester,
  ) async {
    await arrange([living]);
    await tester.open();
    await tester.choose('Ganti TV');
    scans.scan!.add(stranger);
    await tester.settle();
    await tester.click(find.text(stranger.name));
    tester
        .element(find.byType(Scaffold).last)
        .read<PairingBloc>()
        .add(const ConfirmPin('A1B2C3'));
    await tester.settle();
    expect(link.connectedTo, stranger.id);
    expect(store.readAll().map((tv) => tv.id), [stranger.id, living.id]);

    for (final tv in [(living.id, living.name), (stranger.id, stranger.name)]) {
      await tester.choose('Ganti TV');
      await tester.click(find.text(tv.$2));
      expect(find.byType(RemotePage), findsOneWidget);
      expect(find.byType(PairingPage), findsNothing);
      expect(link.connectedTo, tv.$1);
      expect(HiveSavedTvGateway(store).read()!.id, tv.$1);
      expect(store.readAll(), hasLength(2));
    }
    await tester.close();
  });

  for (final fails in [true, false]) {
    testWidgets('${fails ? 'failed' : 'cancelled'} pairing keeps the old TV', (
      tester,
    ) async {
      await arrange([living]);
      await tester.open();
      final before = store.readAll();
      await tester.choose('Ganti TV');
      if (fails) pairing.startError = const DriverPairingException('gagal');
      scans.scan!.add(stranger);
      await tester.settle();
      await tester.click(find.text(stranger.name));
      expect(find.byType(PairingPage), findsOneWidget);

      await tester.systemBack();
      expect(find.byType(DiscoveryPage), findsOneWidget);
      await tester.systemBack();

      expect(find.byType(DiscoveryPage), findsNothing);
      expect(find.text(living.name), findsOneWidget);
      expect(engine.state, isA<AutoConnectReady>());
      expect(link.connectedTo, living.id);
      expect(store.readAll(), before);
      await tester.close();
    });
  }

  testWidgets('saved TVs are listed while scanning and when none is found', (
    tester,
  ) async {
    await arrange([living]);
    await tester.open();
    await tester.choose('Ganti TV');

    expect(find.text(living.name), findsOneWidget);
    expect(find.text('Tersimpan'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await scans.scan!.close();
    await tester.settle();

    expect(find.text(living.name), findsOneWidget);
    expect(find.text('No TVs found'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    await tester.click(find.byTooltip('Scan for TVs'));
    scans.scan!.addError('boom');
    await tester.settle();
    expect(find.text(living.name), findsOneWidget);
    expect(find.text('Discovery Error'), findsOneWidget);
    await tester.close();
  });

  testWidgets('a scanned saved TV is one row, at its new address', (
    tester,
  ) async {
    await arrange([living]);
    await tester.open();
    await tester.choose('Ganti TV');

    scans.scan!.add(
      stranger.copyWith(id: living.id, name: 'x', ipAddress: '10.0.0.77'),
    );
    await tester.settle();

    expect(find.text(living.name), findsOneWidget);
    expect(find.text('10.0.0.77:6466'), findsOneWidget);
    await tester.click(find.text(living.name));
    expect(link.attempts.last, '${living.id}@10.0.0.77');
    expect(store.read()!.host, '10.0.0.77');
    await tester.close();
  });

  for (final entry in {'unreachable': refused, 'rejected': rejected}.entries) {
    testWidgets('${entry.key} fits 320 dp with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await arrange([living]);
      link.onConnect = (_) async => throw entry.value;
      await tester.open();
      await tester.pump(const Duration(seconds: 2));

      expect(tester.takeException(), isNull);
      for (final type in [FilledButton, TextButton]) {
        expect(
          tester.getSize(find.byType(type)).height,
          greaterThanOrEqualTo(48),
        );
      }
      await tester.close();
    });
  }
}
