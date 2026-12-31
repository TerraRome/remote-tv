import '../entities/saved_tv.dart';

/// The remembered TVs.
abstract interface class SavedTvGateway {
  /// The last used TV.
  SavedTv? read();
  SavedTv? byId(String id);

  /// Replaces the entry where it is; no-op if there is none.
  Future<void> update(SavedTv tv);

  /// Upserts [tv] as the last used.
  Future<void> write(SavedTv tv);
}
