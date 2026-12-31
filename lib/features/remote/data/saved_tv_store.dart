import 'dart:convert';

import 'package:injectable/injectable.dart';

import '../../../../core/constants/storage_keys.dart';
import '../../../../core/logger/app_logger.dart';
import '../../../../core/storage/storage_service.dart';
import '../domain/entities/saved_tv.dart';

/// The paired TVs in Hive, most recently connected first.
///
/// No write may await between reading the list and putting it back: Hive makes a
/// put visible at once, so that is what keeps overlapping writes from losing one.
@singleton
final class SavedTvStore {
  final StorageService _storage;

  SavedTvStore({required StorageService storage}) : _storage = storage;

  List<SavedTv> readAll() {
    final raw = _storage.get<String>(StorageKeys.savedTvs);
    if (raw != null) {
      try {
        return [
          for (final entry in jsonDecode(raw) as List<dynamic>) ?_decode(entry),
        ];
      } catch (error, stackTrace) {
        AppLogger.e('[SavedTv] corrupt list, ignoring', error, stackTrace);
      }
    }
    // Before the first write (or after a failed migration) the single old
    // record is all there is.
    final old = _storage.get<String>(StorageKeys.lastConnectedTv);
    if (old == null || old.isEmpty) return [];
    try {
      return [?_decode(jsonDecode(old))];
    } catch (error, stackTrace) {
      AppLogger.e('[SavedTv] corrupt record, ignoring', error, stackTrace);
      return [];
    }
  }

  /// The last used TV.
  SavedTv? read() => readAll().firstOrNull;

  SavedTv? byId(String id) => readAll().where((tv) => tv.id == id).firstOrNull;

  /// Upserts [tv] and moves it to the front.
  Future<void> write(SavedTv tv) =>
      replaceAll([tv, ...readAll().where((other) => other.id != tv.id)]);

  /// Replaces the entry with the same id where it is; no-op if there is none.
  Future<void> update(SavedTv tv) async {
    final all = readAll();
    final index = all.indexWhere((other) => other.id == tv.id);
    if (index < 0) return;
    all[index] = tv;
    await replaceAll(all);
  }

  Future<void> remove(String id) async {
    final old = _storage.get<String>(StorageKeys.lastConnectedTv);
    await replaceAll([...readAll().where((tv) => tv.id != id)]);
    if (old != null && old.contains('"id":${jsonEncode(id)}')) {
      await _storage.delete(StorageKeys.lastConnectedTv);
    }
  }

  Future<void> replaceAll(List<SavedTv> tvs) => _storage.put(
    StorageKeys.savedTvs,
    jsonEncode([for (final tv in tvs) tv.toJson()]),
  );

  SavedTv? _decode(Object? entry) {
    try {
      return SavedTv.fromJson(entry as Map<String, dynamic>);
    } catch (error, stackTrace) {
      AppLogger.e('[SavedTv] corrupt entry, skipping', error, stackTrace);
      return null;
    }
  }
}
