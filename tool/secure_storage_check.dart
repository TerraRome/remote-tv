// Verification harness for the client-certificate keychain round trip.
//
// Runs as a real Flutter app so `flutter_secure_storage` goes through its macOS
// (or Android) platform channel — `flutter test` cannot, it has no plugins.
//
//   flutter run -t tool/secure_storage_check.dart -d macos --dart-define=PHASE=write
//   flutter run -t tool/secure_storage_check.dart -d macos --dart-define=PHASE=read
//
// PHASE=write: generates the cert if missing (CertificateManager.ensureCertificate)
// and prints the key fingerprint.
// PHASE=read:  must find the same certificate and private key without
// regenerating, and print the same fingerprint. Run it after killing the app to
// prove the key survived a restart.
//
// Nothing here is used by the shipping app.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:remote/core/constants/android_tv_constants.dart';
import 'package:remote/core/drivers/android_tv/pairing/certificate_manager.dart';
import 'package:remote/core/drivers/android_tv/pairing/rsa_public_numbers.dart';
import 'package:remote/core/storage/storage_service.dart';
import 'package:remote/di/injection.dart';

const _deviceId = 'secure-storage-check';
const _phase = String.fromEnvironment('PHASE', defaultValue: 'write');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  configureDependencies();

  final storage = getIt<StorageService>();
  await storage.init();
  final certificates = getIt<CertificateManager>();

  try {
    final hadCertificate = await certificates.hasCertificate(_deviceId);
    stdout.writeln('PHASE=$_phase');
    stdout.writeln('hadCertificate=$hadCertificate');

    final certPem = await certificates.ensureCertificate(
      _deviceId,
      commonName: AndroidTvConstants.clientName,
    );
    final keyPem = await certificates.loadPrivateKey(_deviceId);
    final numbers = RsaPublicNumbers.fromCertificatePem(certPem);

    stdout.writeln('certPemBytes=${certPem.length}');
    stdout.writeln('keyPemBytes=${keyPem.length}');
    stdout.writeln(
      'keyPemFingerprint=${sha256.convert(utf8.encode(keyPem)).toString()}',
    );
    stdout.writeln(
      'certFingerprint=${sha256.convert(utf8.encode(certPem)).toString()}',
    );
    stdout.writeln('modulusHex=${numbers.modulus.toRadixString(16).toUpperCase()}');
    stdout.writeln('exponent=${numbers.exponent}');

    if (_phase == 'read' && !hadCertificate) {
      stdout.writeln('RESULT=FAIL regenerated (key did not survive)');
    } else {
      stdout.writeln('RESULT=OK');
    }
  } catch (error, stackTrace) {
    stdout.writeln('RESULT=FAIL $error');
    stderr.writeln(stackTrace);
  }

  // Give the platform channel replies time to flush before the process exits.
  await Future<void>.delayed(const Duration(milliseconds: 300));
  exit(0);
}
