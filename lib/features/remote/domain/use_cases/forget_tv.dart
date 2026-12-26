import 'package:injectable/injectable.dart';

import '../../../../core/drivers/android_tv/pairing/certificate_manager.dart';
import '../../../../core/logger/app_logger.dart';
import '../../data/saved_tv_store.dart';

/// "Lupakan TV ini": drop everything stored for one TV.
///
/// That includes the client identity: it is per TV, and keeping a certificate
/// whose private key was lost would block pairing again.
@lazySingleton
final class ForgetTv {
  ForgetTv(this._store, this._certificates);

  final SavedTvStore _store;
  final CertificateManager _certificates;

  Future<void> call(String deviceId) async {
    AppLogger.i('[forget] forgetting $deviceId');
    // Credentials first: a leftover paired flag would make the next migration
    // list the TV again.
    try {
      await _certificates.delete(deviceId);
    } finally {
      await _store.remove(deviceId);
    }
  }
}
