import 'dart:convert';

import 'package:injectable/injectable.dart';

import '../../../../core/constants/storage_keys.dart';
import '../../../../core/logger/app_logger.dart';
import '../../../../core/storage/storage_service.dart';
import '../domain/entities/saved_tv.dart';

/// Reads and writes the "last TV" record in Hive.
///
/// One TV at a time: pairing is a deliberate user action, so the app remembers
/// the device it was last paired with rather than a fleet.
@singleton
final class SavedTvStore {
  final StorageService _storage;

  SavedTvStore({required StorageService storage}) : _storage = storage;

  SavedTv? read() {
    final raw = _storage.get<String>(StorageKeys.lastConnectedTv);
    if (raw == null || raw.isEmpty) return null;
    try {
      return SavedTv.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (error, stackTrace) {
      AppLogger.e('[SavedTv] corrupt record, ignoring', error, stackTrace);
      return null;
    }
  }

  Future<void> write(SavedTv tv) =>
      _storage.put(StorageKeys.lastConnectedTv, jsonEncode(tv.toJson()));

  Future<void> clear() => _storage.delete(StorageKeys.lastConnectedTv);
}
