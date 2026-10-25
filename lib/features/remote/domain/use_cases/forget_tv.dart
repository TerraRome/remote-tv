import 'package:injectable/injectable.dart';

import '../../../../core/drivers/android_tv/pairing/certificate_manager.dart';
import '../../../../core/logger/app_logger.dart';
import '../../data/saved_tv_store.dart';

/// "Lupakan TV ini": drop the remembered TV and the TV's certificate.
///
/// The *client* certificate is deliberately kept: it is this installation's
/// identity, reused for every TV, and re-pairing a forgotten TV would otherwise
/// have to mint a new key pair for no reason.
@lazySingleton
final class ForgetTv {
  ForgetTv(this._store, this._certificates);

  final SavedTvStore _store;
  final CertificateManager _certificates;

  Future<void> call(String deviceId) async {
    AppLogger.i('[forget] forgetting $deviceId');
    await _certificates.deleteServerCertificate(deviceId);
    await _store.clear();
  }
}
