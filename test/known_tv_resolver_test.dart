import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/constants/storage_keys.dart';
import 'package:remote/core/drivers/android_tv/transport/tv_mac_probe.dart';
import 'package:remote/features/discovery/domain/entities/tv_device.dart';
import 'package:remote/features/remote/data/known_tv_resolver.dart';
import 'package:remote/features/remote/data/saved_tv_store.dart';
import 'package:remote/features/remote/domain/entities/saved_tv.dart';

import 'fake_storage.dart';

/// MAC of test/fixtures/server_cert.pem.
const mac = 'c4:74:1e:be:b4:77';
const macId = 'android-tv-c4-74-1e-be-b4-77';
const otherMacId = 'android-tv-20-72-a9-51-33-26';

final class FakeProbe implements TvMacProbe {
  String? answer;
  final hosts = <String>[];

  @override
  Future<String?> read(String host) async {
    hosts.add(host);
    return answer;
  }
}

SavedTv saved(String id, {String host = '10.0.0.1'}) =>
    SavedTv(id: id, name: id, host: host, port: 6466, paired: true);

TvDevice device(String id, {String ip = '10.0.0.9'}) => TvDevice(
  id: id,
  name: 'TV',
  ipAddress: ip,
  port: 6466,
  deviceType: 'android_tv',
);

void main() {
  late FakeStorage fake;
  late SavedTvStore store;
  late FakeProbe probe;
  late KnownTvResolver resolver;

  setUp(() {
    fake = FakeStorage();
    store = SavedTvStore(storage: fake.storage);
    probe = FakeProbe();
    resolver = KnownTvResolver(store, fake.certificates, probe);
  });

  test('a TV saved as its address takes the real name seen', () async {
    await store.write(saved(macId).copyWith(name: '10.0.0.1'));

    expect((await resolver.resolve(device(macId))).saved!.name, 'TV');
  });

  test('a real saved name is kept', () async {
    await store.write(saved(macId).copyWith(name: 'Kamar'));

    expect((await resolver.resolve(device(macId))).saved!.name, 'Kamar');
  });

  test('same id is saved, with the current address, no network', () async {
    await store.write(saved(macId));

    final result = await resolver.resolve(device(macId));

    expect(result.saved, saved(macId, host: '10.0.0.9'));
    expect(probe.hosts, isEmpty);
    expect(store.read()!.host, '10.0.0.1', reason: 'the caller persists');
  });

  test('matches by the MAC id read from the TV', () async {
    await store.write(saved(macId));
    probe.answer = mac;

    final result = await resolver.resolve(device('android-tv-10-0-0-9'));

    expect(result.saved!.id, macId);
    expect(result.device.id, macId);
  });

  test('matches by the MAC in the stored TV certificate', () async {
    await store.write(saved('android-tv-name-tv'));
    await fake.storage.put(
      StorageKeys.androidTvServerCertificate('android-tv-name-tv'),
      File('test/fixtures/server_cert.pem').readAsStringSync(),
    );
    probe.answer = mac;

    final result = await resolver.resolve(device(otherMacId));

    expect(result.saved!.id, 'android-tv-name-tv');
    expect(result.device.id, 'android-tv-name-tv');
  });

  test('unknown TV gets the MAC id', () async {
    probe.answer = mac;

    final result = await resolver.resolve(device('android-tv-name-tv'));

    expect(result.saved, isNull);
    expect(result.device.id, macId);
  });

  test('unreadable MAC falls back to the address for non-MAC ids', () async {
    await store.write(saved(macId, host: '10.0.0.9'));

    final byName = await resolver.resolve(device('android-tv-name-tv'));
    expect(byName.saved!.id, macId);
    expect(byName.device.id, macId);

    final byMac = await resolver.resolve(device(otherMacId));
    expect(byMac.saved, isNull);
    expect(byMac.device.id, otherMacId);
  });

  test('quickMatch: same id, or non-MAC id at the same host', () async {
    await store.write(saved(macId, host: '10.0.0.9'));

    expect(resolver.quickMatch(device(macId, ip: '10.0.0.2'))!.id, macId);
    expect(resolver.quickMatch(device('android-tv-10-0-0-9'))!.id, macId);
    expect(resolver.quickMatch(device(otherMacId)), isNull);
    expect(probe.hosts, isEmpty);
  });
}
