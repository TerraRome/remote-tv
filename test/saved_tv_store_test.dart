import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/constants/storage_keys.dart';
import 'package:remote/features/remote/data/saved_tv_store.dart';
import 'package:remote/features/remote/domain/entities/saved_tv.dart';
import 'package:remote/features/remote/domain/use_cases/forget_tv.dart';

import 'fake_storage.dart';

SavedTv tv(String id, {String host = '10.0.0.1'}) =>
    SavedTv(id: id, name: id, host: host, port: 6466, paired: true);

void main() {
  late FakeStorage fake;
  late SavedTvStore store;
  List<String> ids() => [for (final t in store.readAll()) t.id];

  setUp(() {
    fake = FakeStorage();
    store = SavedTvStore(storage: fake.storage);
  });

  test('write upserts and moves to front; update keeps the order', () async {
    await store.write(tv('a'));
    await store.write(tv('b'));
    expect(ids(), ['b', 'a']);
    expect(store.read()!.id, 'b');

    await store.write(tv('a', host: '10.0.0.2'));
    expect(ids(), ['a', 'b']);

    await store.update(tv('b', host: '10.0.0.3'));
    expect(ids(), ['a', 'b']);
    expect(store.byId('b')!.host, '10.0.0.3');

    await store.update(tv('missing'));
    expect(ids(), ['a', 'b']);

    await store.remove('a');
    expect(ids(), ['b']);
    expect(store.byId('a'), isNull);
  });

  test('overlapping writes lose nothing', () async {
    await Future.wait([store.write(tv('a')), store.write(tv('b'))]);
    expect(ids(), ['b', 'a']);
  });

  test('a corrupt entry is skipped, the others stay', () {
    fake.box.data[StorageKeys.savedTvs] = jsonEncode([
      {'id': 'broken'},
      tv('a').toJson(),
      42,
    ]);
    expect(ids(), ['a']);
  });

  test('the old record is read, and survives the first write', () async {
    fake.box.data[StorageKeys.lastConnectedTv] = jsonEncode(tv('old').toJson());
    expect(ids(), ['old']);

    await store.write(tv('new'));
    expect(ids(), ['new', 'old']);
  });

  test('forgetting removes one TV completely, the others stay', () async {
    fake.box.data[StorageKeys.lastConnectedTv] = jsonEncode(tv('a').toJson());
    await store.write(tv('b'));
    for (final id in ['a', 'b']) {
      await fake.storage.put(StorageKeys.androidTvPaired(id), true);
      await fake.storage.put(StorageKeys.androidTvCertificate(id), 'cert');
      fake.secure.data[StorageKeys.androidTvPrivateKey(id)] = 'key';
    }

    await ForgetTv(store, fake.certificates)('a');

    expect(ids(), ['b']);
    expect(fake.box.data[StorageKeys.lastConnectedTv], isNull);
    expect(fake.box.data.keys.where((k) => '$k'.contains('.a.')), isEmpty);
    expect(fake.secure.data.keys, [StorageKeys.androidTvPrivateKey('b')]);
  });
}
