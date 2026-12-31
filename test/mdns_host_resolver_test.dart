import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/constants/storage_keys.dart';
import 'package:remote/features/discovery/domain/entities/tv_device.dart';
import 'package:remote/features/discovery/domain/repositories/discovery_repository.dart';
import 'package:remote/features/discovery/domain/use_cases/watch_discovered_tvs.dart';
import 'package:remote/features/remote/data/auto_connect_gateways.dart';
import 'package:remote/features/remote/data/known_tv_resolver.dart';
import 'package:remote/features/remote/data/saved_tv_store.dart';
import 'package:remote/features/remote/domain/entities/saved_tv.dart';

import 'fake_storage.dart';
import 'known_tv_resolver_test.dart' show FakeProbe, device, mac, macId, saved;

final class FakeDiscovery implements DiscoveryRepository {
  final devices = StreamController<TvDevice>();
  bool stopped = false;

  @override
  Stream<TvDevice> watchDevices() => devices.stream;

  @override
  Future<List<TvDevice>> getDevices() async => const [];

  @override
  Future<void> stopDiscovery() async => stopped = true;
}

void main() {
  late FakeDiscovery discovery;
  late FakeProbe probe;
  late MdnsHostResolver resolver;
  late FakeStorage fake;
  late SavedTvStore store;

  setUp(() async {
    fake = FakeStorage();
    store = SavedTvStore(storage: fake.storage);
    await store.write(
      const SavedTv(
        id: macId,
        name: 'TV',
        host: '10.0.0.1',
        port: 6466,
        paired: true,
      ),
    );
    discovery = FakeDiscovery();
    probe = FakeProbe();
    resolver = MdnsHostResolver(
      WatchDiscoveredTvs(discovery),
      KnownTvResolver(store, fake.certificates, probe),
    );
  });

  test('exact id match; the shared scan is left running', () async {
    discovery.devices.add(device(macId));

    expect(await resolver.resolve(macId), '10.0.0.9');
    expect(discovery.stopped, isFalse);
    expect(discovery.devices.hasListener, isFalse);
    expect(probe.hosts, isEmpty);
  });

  test('a device without a MAC id is identified by its certificate', () async {
    probe.answer = mac;
    discovery.devices.add(device('android-tv-name-tv'));
    unawaited(discovery.devices.close());

    expect(await resolver.resolve(macId), '10.0.0.9');
  });

  test('a TV still saved under a name id is found by its MAC id', () async {
    const nameId = 'android-tv-name-tv';
    await store.remove(macId);
    await store.write(saved(nameId));
    await fake.storage.put(
      StorageKeys.androidTvServerCertificate(nameId),
      File('test/fixtures/server_cert.pem').readAsStringSync(),
    );
    probe.answer = mac;
    discovery.devices.add(device(macId));
    unawaited(discovery.devices.close());

    expect(await resolver.resolve(nameId), '10.0.0.9');
  });

  test('a scan that ends without the TV gives null', () async {
    discovery.devices.add(device('android-tv-20-72-a9-51-33-26'));
    unawaited(discovery.devices.close());

    expect(await resolver.resolve(macId), isNull);
  });

  testWidgets('gives up after 15 s in total', (tester) async {
    String? result = 'pending';
    unawaited(resolver.resolve(macId).then((value) => result = value));

    // Other devices keep arriving; that must not extend the limit.
    for (var second = 0; second < 14; second++) {
      discovery.devices.add(device('android-tv-20-72-a9-51-33-26'));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(result, 'pending');

    await tester.pump(const Duration(seconds: 1));
    expect(result, isNull);
    expect(discovery.stopped, isFalse);
    expect(discovery.devices.hasListener, isFalse);
  });
}
