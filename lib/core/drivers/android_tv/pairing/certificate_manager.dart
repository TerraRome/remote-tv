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
///
/// The same client certificate is presented on both the pairing port (6467) and
/// the remote port (6466), and the TV remembers it after pairing, so it must
/// never be regenerated once it exists.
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
    final key = await _secureStorage.read(
      key: StorageKeys.androidTvPrivateKey(deviceId),
    );
    return key != null;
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

  /// Persist the TV's certificate (PEM) captured during pairing, plus the
  /// address it was reached at and the fact that pairing succeeded.
  Future<void> savePairedDevice({
    required String deviceId,
    required String host,
    required String serverCertificatePem,
  }) async {
    await _storage.put(
      StorageKeys.androidTvServerCertificate(deviceId),
      serverCertificatePem,
    );
    await _storage.put(StorageKeys.androidTvHost(deviceId), host);
    await _storage.put(StorageKeys.androidTvPaired(deviceId), true);
    AppLogger.i('[cert] stored TV certificate for $deviceId ($host)');
  }

  /// The TV's certificate PEM, captured at pairing time.
  String? loadServerCertificate(String deviceId) =>
      _storage.get<String>(StorageKeys.androidTvServerCertificate(deviceId));

  /// Whether pairing with [deviceId] completed.
  bool isPaired(String deviceId) =>
      _storage.get<bool>(StorageKeys.androidTvPaired(deviceId)) ?? false;

  /// Last address this device was paired at.
  String? loadHost(String deviceId) =>
      _storage.get<String>(StorageKeys.androidTvHost(deviceId));

  /// Delete stored certificate and private key for [deviceId].
  Future<void> delete(String deviceId) async {
    await _storage.delete(StorageKeys.androidTvCertificate(deviceId));
    await _storage.delete(StorageKeys.androidTvServerCertificate(deviceId));
    await _storage.delete(StorageKeys.androidTvPaired(deviceId));
    await _storage.delete(StorageKeys.androidTvHost(deviceId));
    await _secureStorage.delete(key: StorageKeys.androidTvPrivateKey(deviceId));
  }

  /// Drop only the TV's certificate and the paired flag.
  ///
  /// Used by "Lupakan TV ini": our own client identity is shared by every TV, so
  /// it must survive forgetting one of them.
  Future<void> deleteServerCertificate(String deviceId) async {
    await _storage.delete(StorageKeys.androidTvServerCertificate(deviceId));
    await _storage.delete(StorageKeys.androidTvPaired(deviceId));
    await _storage.delete(StorageKeys.androidTvHost(deviceId));
    AppLogger.i('[cert] forgot TV certificate for $deviceId');
  }
}
