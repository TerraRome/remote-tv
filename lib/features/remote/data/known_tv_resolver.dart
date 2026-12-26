import 'package:injectable/injectable.dart';

import '../../../core/discovery/device_identity.dart';
import '../../../core/discovery/providers/manual/manual_address.dart';
import '../../../core/drivers/android_tv/pairing/certificate_manager.dart';
import '../../../core/drivers/android_tv/transport/tv_mac_probe.dart';
import '../../discovery/domain/entities/tv_device.dart';
import '../domain/entities/saved_tv.dart';
import 'saved_tv_store.dart';

/// Answers "is this a saved TV?" for a discovered or typed-in device.
@lazySingleton
final class KnownTvResolver {
  KnownTvResolver(this._store, this._certificates, this._probe);

  final SavedTvStore _store;
  final CertificateManager _certificates;
  final TvMacProbe _probe;

  /// Match without network, for marking list rows.
  SavedTv? quickMatch(TvDevice device) =>
      _store.byId(device.id) ?? _atSameAddress(device);

  /// For a match, `saved` carries the device's current address and `device`
  /// the saved id. Nothing is persisted here.
  Future<({SavedTv? saved, TvDevice device})> resolve(TvDevice device) async {
    final byId = _store.byId(device.id);
    if (byId != null) return _match(byId, device);

    final mac = await _probe.read(device.ipAddress);
    if (mac == null) {
      final byAddress = _atSameAddress(device);
      if (byAddress != null) return _match(byAddress, device);
      return (saved: null, device: device);
    }

    final macId = androidTvDeviceId(
      ipAddress: device.ipAddress,
      bluetoothMac: mac,
    );
    final byMac = _store.byId(macId) ?? _byCertificate(mac);
    if (byMac != null) return _match(byMac, device);
    return (
      saved: null,
      device: isMacBasedId(device.id) ? device : device.copyWith(id: macId),
    );
  }

  /// An address proves nothing against a hardware id.
  SavedTv? _atSameAddress(TvDevice device) => isMacBasedId(device.id)
      ? null
      : _store.readAll().where((tv) => tv.host == device.ipAddress).firstOrNull;

  SavedTv? _byCertificate(String mac) => _store.readAll().where((tv) {
    final pem = _certificates.loadServerCertificate(tv.id);
    return pem != null && macFromCertificatePem(pem) == mac;
  }).firstOrNull;

  ({SavedTv? saved, TvDevice device}) _match(SavedTv tv, TvDevice device) => (
    saved: tv.copyWith(
      // A TV first added by address gets its real name once one is seen.
      name: normalizeIpv4(tv.name) != null && normalizeIpv4(device.name) == null
          ? device.name
          : tv.name,
      host: device.ipAddress,
      port: device.port == 0 ? tv.port : device.port,
    ),
    device: device.copyWith(id: tv.id),
  );
}
