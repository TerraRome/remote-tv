import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:injectable/injectable.dart';

import '../../../core/constants/android_tv_constants.dart';
import '../../../core/constants/storage_keys.dart';
import '../../../core/discovery/device_identity.dart';
import '../../../core/drivers/android_tv/pairing/certificate_manager.dart';
import '../../../core/logger/app_logger.dart';
import '../../../core/storage/storage_service.dart';
import '../domain/entities/saved_tv.dart';
import 'saved_tv_store.dart';

/// Brings earlier pairings into the saved TV list and onto MAC based ids.
///
/// Runs on every start: idempotent, never throws, and an interrupted run is
/// finished by the next one.
@lazySingleton
final class SavedTvMigration {
  SavedTvMigration(
    this._store,
    this._storage,
    this._certificates,
    this._secureStorage,
  );

  final SavedTvStore _store;
  final StorageService _storage;
  final CertificateManager _certificates;
  final FlutterSecureStorage _secureStorage;

  Future<void> run() async {
    try {
      await _listPairedTvs();
    } catch (error, stackTrace) {
      AppLogger.e('[migration] listing failed', error.runtimeType, stackTrace);
    }
    for (final tv in _store.readAll()) {
      if (isMacBasedId(tv.id)) continue;
      try {
        await _rename(tv.id);
      } catch (error, stackTrace) {
        // The type only: a keystore error message may quote what it stored.
        AppLogger.e(
          '[migration] ${tv.id} left as is',
          error.runtimeType,
          stackTrace,
        );
      }
    }
  }

  Future<void> _listPairedTvs() async {
    final listed = _store.readAll();
    final known = {for (final tv in listed) tv.id};
    final missing = <SavedTv>[];
    for (final key in _storage.keys) {
      final id = StorageKeys.pairedDeviceId(key);
      if (id == null || known.contains(id) || !_certificates.isPaired(id)) {
        continue;
      }
      final host = _certificates.loadHost(id);
      missing.add(
        SavedTv(
          id: id,
          name: host ?? id,
          host: host ?? '',
          port: AndroidTvConstants.remotePort,
          paired: true,
        ),
      );
    }
    final created = _storage.get<String>(StorageKeys.savedTvs) != null;
    if (missing.isEmpty && (created || listed.isEmpty)) return;
    await _store.replaceAll([...listed, ...missing]);
  }

  /// Copy, update the list, then remove the old copy.
  Future<void> _rename(String oldId) async {
    final serverPem = _certificates.loadServerCertificate(oldId);
    final mac = serverPem == null ? null : macFromCertificatePem(serverPem);
    if (mac == null) return;
    final newId = androidTvDeviceId(ipAddress: '', bluetoothMac: mac);

    final key = await _secureStorage.read(
      key: StorageKeys.androidTvPrivateKey(oldId),
    );
    final certificate = _storage.get<String>(
      StorageKeys.androidTvCertificate(oldId),
    );
    if (key == null || certificate == null) return;

    if (!_certificates.isPaired(newId)) {
      await _secureStorage.write(
        key: StorageKeys.androidTvPrivateKey(newId),
        value: key,
      );
      await _storage.put(StorageKeys.androidTvCertificate(newId), certificate);
      await _storage.put(
        StorageKeys.androidTvServerCertificate(newId),
        serverPem!,
      );
      final host = _certificates.loadHost(oldId);
      if (host != null) {
        await _storage.put(StorageKeys.androidTvHost(newId), host);
      }
      // Last: the flag is what marks the copy as complete.
      await _storage.put(StorageKeys.androidTvPaired(newId), true);
    } else if (_storage.get<String>(StorageKeys.androidTvCertificate(newId)) !=
        certificate) {
      // A separate pairing. Only an interrupted rename of this TV shares our
      // client certificate.
      return;
    }

    // After an interruption both ids can be listed. The earlier entry is the
    // real one, the later one was rebuilt from the keys.
    final all = _store.readAll();
    bool isThisTv(SavedTv tv) => tv.id == oldId || tv.id == newId;
    final first = all.indexWhere(isThisTv);
    await _store.replaceAll([
      for (final (index, tv) in all.indexed)
        if (index == first) tv.copyWith(id: newId) else if (!isThisTv(tv)) tv,
    ]);

    // The flag first, so a half removed pairing is never listed again.
    await _storage.delete(StorageKeys.androidTvPaired(oldId));
    await _certificates.delete(oldId);
    AppLogger.i('[migration] $oldId is now $newId');
  }
}
