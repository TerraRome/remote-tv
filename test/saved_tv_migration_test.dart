import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/constants/storage_keys.dart';
import 'package:remote/features/remote/data/saved_tv_migration.dart';
import 'package:remote/features/remote/data/saved_tv_store.dart';
import 'package:remote/features/remote/domain/entities/saved_tv.dart';
import 'package:remote/features/remote/domain/use_cases/forget_tv.dart';

import 'fake_storage.dart';

const oldId = 'android-tv-name-tv';
const macId = 'android-tv-c4-74-1e-be-b4-77';
const otherId = 'android-tv-10-0-0-5';

void main() {
  final serverPem = File('test/fixtures/server_cert.pem').readAsStringSync();

  late FakeStorage fake;
  late SavedTvStore store;
  late SavedTvMigration migration;
  List<String> ids() => [for (final t in store.readAll()) t.id];

  void pair(String id, {String? host, String? server}) {
    fake.box.data.addAll({
      StorageKeys.androidTvCertificate(id): 'client of $id',
      StorageKeys.androidTvServerCertificate(id): ?server,
      StorageKeys.androidTvHost(id): ?host,
      StorageKeys.androidTvPaired(id): true,
    });
    fake.secure.data[StorageKeys.androidTvPrivateKey(id)] = 'key of $id';
  }

  bool usable(String id) =>
      fake.certificates.isPaired(id) &&
      fake.box.data[StorageKeys.androidTvCertificate(id)] != null &&
      fake.secure.data[StorageKeys.androidTvPrivateKey(id)] != null;

  bool anyLeft(String id) =>
      fake.box.data.keys.any((k) => '$k'.contains('.$id.')) ||
      fake.secure.data.containsKey(StorageKeys.androidTvPrivateKey(id));

  /// The last used TV has a name id; another one is only known by its keys.
  void setUpOldInstall() {
    fake = FakeStorage();
    store = SavedTvStore(storage: fake.storage);
    migration = SavedTvMigration(
      store,
      fake.storage,
      fake.certificates,
      fake.secure,
    );
    fake.box.data[StorageKeys.lastConnectedTv] = jsonEncode(
      const SavedTv(
        id: oldId,
        name: 'TV Ruang Tamu',
        host: '10.0.0.1',
        port: 6466,
        paired: true,
      ).toJson(),
    );
    pair(oldId, host: '10.0.0.1', server: serverPem);
    pair(otherId);
  }

  setUp(setUpOldInstall);

  void expectMigrated({bool interrupted = false}) {
    expect(ids(), [macId, otherId]);
    expect(store.read()!.name, 'TV Ruang Tamu');
    expect(usable(macId), isTrue);
    expect(usable(otherId), isTrue);
    expect(fake.certificates.isPaired(oldId), isFalse);
    // A run cut off while removing the old copy may leave unused bytes behind.
    if (!interrupted) expect(anyLeft(oldId), isFalse);
    expect(
      fake.secure.data[StorageKeys.androidTvPrivateKey(macId)],
      'key of $oldId',
    );
    expect(
      fake.box.data[StorageKeys.androidTvServerCertificate(macId)],
      serverPem,
    );
  }

  test('lists every paired TV and moves old ids to the MAC id', () async {
    await migration.run();
    expectMigrated();
    expect(store.byId(otherId)!.name, otherId);
    expect(store.byId(otherId)!.port, 6466);
    expect(fake.box.data[StorageKeys.lastConnectedTv], isNotNull);

    final snapshot = {...fake.box.data};
    await migration.run();
    expect(fake.box.data, snapshot);
  });

  test('an interruption at any write loses no pairing', () async {
    for (var writes = 0; writes < 14; writes++) {
      setUpOldInstall();
      fake.box.writesLeft = writes;
      await migration.run();
      expect(
        ids().any(usable),
        isTrue,
        reason: 'interrupted after $writes writes',
      );
      expect(usable(oldId) || usable(macId), isTrue, reason: '$writes');

      fake.box.writesLeft = null;
      await migration.run();
      expectMigrated(interrupted: true);
    }
  });

  test('leaves a TV alone when its key cannot be read', () async {
    fake.secure.failReads = true;
    await migration.run();
    expect(ids(), [oldId, otherId]);
    expect(anyLeft(macId), isFalse);

    fake.secure
      ..failReads = false
      ..data.remove(StorageKeys.androidTvPrivateKey(oldId));
    await migration.run();
    expect(ids(), [oldId, otherId]);
    expect(anyLeft(macId), isFalse);
  });

  test('never overwrites an existing pairing under the MAC id', () async {
    pair(macId, host: '10.0.0.2');
    await migration.run();
    expect(ids(), unorderedEquals([oldId, macId, otherId]));
    expect(usable(oldId), isTrue);
    expect(
      fake.secure.data[StorageKeys.androidTvPrivateKey(macId)],
      'key of $macId',
    );
  });

  test('a forgotten TV does not come back', () async {
    await migration.run();
    final forget = ForgetTv(store, fake.certificates);
    await forget(macId);
    await forget(otherId);

    await migration.run();

    expect(ids(), isEmpty);
  });
}
