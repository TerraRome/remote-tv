import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:injectable/injectable.dart';

import '../../../constants/storage_keys.dart';
import '../../../logger/app_logger.dart';
import '../../../storage/storage_service.dart';
import 'client_certificate_generator.dart';

/// Per-device X.509 client certificate, generated once and then reused.
///
/// Split storage: the private key goes to the platform keystore
/// (`flutter_secure_storage`), the certificate PEM to Hive. The certificate is
/// public data; the key is not.
@singleton
final class CertificateManager {
  final StorageService _storage;
  final FlutterSecureStorage _secureStorage;

  CertificateManager({
    required StorageService storage,
    required FlutterSecureStorage secureStorage,
  }) : _storage = storage,
       _secureStorage = secureStorage;

  /// Returns the client certificate PEM for [deviceId], generating a new
  /// key+cert pair on first call. Idempotent: never regenerates.
  Future<String> ensureCertificate(
    String deviceId, {
    required String commonName,
  }) async {
    final existing = _storage.get<String>(
      StorageKeys.androidTvCertificate(deviceId),
    );
    if (existing != null) return existing;

    AppLogger.i('[cert] generating client certificate for $deviceId');
    final generated = ClientCertificateGenerator.generate(commonName);
    await _secureStorage.write(
      key: StorageKeys.androidTvPrivateKey(deviceId),
      value: generated.privateKeyPem,
    );
    await _storage.put(
      StorageKeys.androidTvCertificate(deviceId),
      generated.certificatePem,
    );
    return generated.certificatePem;
  }

  /// Check if a certificate + private key exist for [deviceId].
  Future<bool> hasCertificate(String deviceId) async {
    final cert = _storage.get<String>(
      StorageKeys.androidTvCertificate(deviceId),
    );
    if (cert == null) return false;
    return await _secureStorage.read(
          key: StorageKeys.androidTvPrivateKey(deviceId),
        ) !=
        null;
  }

  /// Load the certificate PEM for [deviceId].
  String loadCertificate(String deviceId) {
    final value = _storage.get<String>(
      StorageKeys.androidTvCertificate(deviceId),
    );
    if (value == null) {
      throw StateError('No certificate found for device $deviceId');
    }
    return value;
  }

  /// Load the private key PEM (PKCS#1) for [deviceId].
  Future<String> loadPrivateKey(String deviceId) async {
    final value = await _secureStorage.read(
      key: StorageKeys.androidTvPrivateKey(deviceId),
    );
    if (value == null) {
      throw StateError('No private key found for device $deviceId');
    }
    return value;
  }

  /// Delete stored certificate and private key for [deviceId].
  Future<void> delete(String deviceId) async {
    await _storage.delete(StorageKeys.androidTvCertificate(deviceId));
    await _secureStorage.delete(key: StorageKeys.androidTvPrivateKey(deviceId));
  }
}
