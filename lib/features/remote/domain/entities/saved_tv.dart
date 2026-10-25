import 'package:freezed_annotation/freezed_annotation.dart';

part 'saved_tv.freezed.dart';
part 'saved_tv.g.dart';

/// A TV the user has paired with, remembered across launches.
///
/// Stored in Hive under [StorageKeys.lastConnectedTv] as JSON. The client
/// certificate and the TV certificate live elsewhere (secure storage / Hive
/// keyed by [id]); this is only what is needed to reconnect without discovery.
@freezed
class SavedTv with _$SavedTv {
  const factory SavedTv({
    /// Stable identity — survives a DHCP change. See `androidTvDeviceId`.
    required String id,
    required String name,

    /// Last known address. Refreshed by a short mDNS scan when it goes stale.
    required String host,
    required int port,
    required bool paired,
    DateTime? lastConnectedAt,
  }) = _SavedTv;

  factory SavedTv.fromJson(Map<String, dynamic> json) =>
      _$SavedTvFromJson(json);
}
