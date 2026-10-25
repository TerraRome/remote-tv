import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/drivers/android_tv/pairing/client_certificate_generator.dart';
import 'package:remote/core/drivers/android_tv/pairing/pairing_secret.dart';
import 'package:remote/core/drivers/android_tv/pairing/rsa_public_numbers.dart';

/// Golden vectors produced by the reference implementation:
/// `androidtvremote2` v0.3.2 `pairing.py::async_finish_pairing`, via
/// `tool/gen_vectors.py`. Regenerate with that script — never hand-edit.
void main() {
  final fixtures = Directory('test/fixtures');
  final vectors =
      jsonDecode(
            File(
              '${fixtures.path}/pairing_secret_vectors.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  final clientCertPem = File(
    '${fixtures.path}/client_cert.pem',
  ).readAsStringSync();
  final serverCertDer = Uint8List.fromList(
    _hexToBytes(vectors['server_cert_der_hex'] as String),
  );

  group('PairingSecret', () {
    final secretVectors = (vectors['vectors'] as List)
        .cast<Map<String, dynamic>>();

    test('vectors cover more than one code', () {
      expect(secretVectors.length, greaterThanOrEqualTo(3));
    });

    for (final vector in secretVectors) {
      final code = vector['code'] as String;
      test('matches reference SHA-256 for code $code', () {
        final secret = PairingSecret.compute(
          clientCertificatePem: clientCertPem,
          serverCertificateDer: serverCertDer,
          code: code,
        );
        expect(_hex(secret), vector['secret_hex']);
      });
    }

    test('rejects a code that is not 6 hex symbols', () {
      expect(
        () => PairingSecret.compute(
          clientCertificatePem: clientCertPem,
          serverCertificateDer: serverCertDer,
          code: 'A1B2C',
        ),
        throwsArgumentError,
      );
    });

    test('matchesCodePrefix mirrors the reference prefix check', () {
      // The TV prints a code whose first byte equals the digest's first byte;
      // reference rejects on mismatch. Vector codes are arbitrary, so use a
      // synthetic digest.
      final secret = Uint8List.fromList([0xA1, ...List.filled(31, 0)]);
      expect(PairingSecret.matchesCodePrefix(secret, 'A1B2C3'), isTrue);
      expect(PairingSecret.matchesCodePrefix(secret, '00B2C3'), isFalse);
    });
  });

  group('RsaPublicNumbers', () {
    test('client modulus/exponent match the reference extraction', () {
      final numbers = RsaPublicNumbers.fromCertificatePem(clientCertPem);
      expect(
        numbers.modulus.toRadixString(16).toUpperCase(),
        vectors['client']['modulus_hex'],
      );
      expect(
        numbers.exponent.toRadixString(16).toUpperCase(),
        vectors['client']['exponent_hex'],
      );
    });

    test('server DER parsing matches the PEM parsing', () {
      final fromDer = RsaPublicNumbers.fromCertificateDer(serverCertDer);
      final fromPem = RsaPublicNumbers.fromCertificatePem(
        File('${fixtures.path}/server_cert.pem').readAsStringSync(),
      );
      expect(fromDer.modulus, fromPem.modulus);
      expect(fromDer.exponent, fromPem.exponent);
    });

    test('modulus bytes are the raw big-endian integer, no leading zero', () {
      final numbers = RsaPublicNumbers.fromCertificatePem(clientCertPem);
      final bytes = numbers.modulusBytes;
      expect(bytes.length, 256); // 2048-bit key
      expect(bytes.first, isNot(0));
      expect(
        _hex(bytes),
        vectors['client']['modulus_hex'].toString().toLowerCase(),
      );
    });

    test('exponent bytes carry the reference leading 0 nibble', () {
      final numbers = RsaPublicNumbers.fromCertificatePem(clientCertPem);
      // "010001" -> bytes 01 00 01
      expect(_hex(numbers.exponentBytes), '010001');
    });
  });

  group('ClientCertificateGenerator', () {
    test('generates a cert openssl accepts with reference parameters', () async {
      final generated = ClientCertificateGenerator.generate('remote-tv');
      final dir = await Directory.systemTemp.createTemp('remote_tv_cert');
      addTearDown(() => dir.delete(recursive: true));
      final certFile = File('${dir.path}/cert.pem');
      final keyFile = File('${dir.path}/key.pem');
      await certFile.writeAsString(generated.certificatePem);
      await keyFile.writeAsString(generated.privateKeyPem);

      final text = await _openssl([
        'x509',
        '-in',
        certFile.path,
        '-text',
        '-noout',
      ]);
      expect(text, contains('Serial Number: 1000'));
      expect(text, contains('Signature Algorithm: sha256WithRSAEncryption'));
      expect(text, contains('CA:TRUE'));
      expect(text, contains('pathlen:0'));
      expect(text, contains('DNS:remote-tv'));
      expect(text, contains('Public-Key: (2048 bit)'));
      expect(text, matches(RegExp(r'Subject: CN ?= ?remote-tv')));
      expect(text, contains('Exponent: 65537'));

      // 10 * 365 days.
      final dates = await _openssl([
        'x509',
        '-in',
        certFile.path,
        '-noout',
        '-dates',
      ]);
      final notBefore = _parseDate(dates, 'notBefore=');
      final notAfter = _parseDate(dates, 'notAfter=');
      expect(notAfter.difference(notBefore).inDays, 3650);

      // The key must be usable: openssl re-reads it and reports the same modulus.
      final certModulus = (await _openssl([
        'x509',
        '-in',
        certFile.path,
        '-noout',
        '-modulus',
      ])).trim().split('=').last.toUpperCase();
      final keyModulus = (await _openssl([
        'rsa',
        '-in',
        keyFile.path,
        '-noout',
        '-modulus',
      ])).trim().split('=').last.toUpperCase();
      expect(keyModulus, certModulus);

      // ... and the Dart-side parse agrees with openssl.
      final parsed = RsaPublicNumbers.fromCertificatePem(
        generated.certificatePem,
      );
      expect(parsed.modulus.toRadixString(16).toUpperCase(), certModulus);
      expect(parsed.exponent, BigInt.from(65537));
    });

    test('private key is PKCS#1 like the reference', () {
      final generated = ClientCertificateGenerator.generate('remote-tv');
      expect(
        generated.privateKeyPem,
        startsWith('-----BEGIN RSA PRIVATE KEY-----'),
      );
      expect(
        CryptoUtils.rsaPrivateKeyFromPemPkcs1(
          generated.privateKeyPem,
        ).n!.bitLength,
        2048,
      );
    });
  });
}

Future<String> _openssl(List<String> args) async {
  final result = await Process.run('openssl', args);
  if (result.exitCode != 0) {
    fail('openssl ${args.join(' ')} failed: ${result.stderr}');
  }
  return result.stdout as String;
}

DateTime _parseDate(String text, String prefix) {
  final line = const LineSplitter()
      .convert(text)
      .firstWhere((l) => l.startsWith(prefix), orElse: () => '');
  expect(line, isNotEmpty);
  // e.g. "notBefore=Oct 25 09:19:54 2026 GMT"
  final parts = line
      .substring(prefix.length)
      .replaceFirst(' GMT', '')
      .split(' ');
  const months = {
    'Jan': 1,
    'Feb': 2,
    'Mar': 3,
    'Apr': 4,
    'May': 5,
    'Jun': 6,
    'Jul': 7,
    'Aug': 8,
    'Sep': 9,
    'Oct': 10,
    'Nov': 11,
    'Dec': 12,
  };
  final hms = parts[2].split(':');
  return DateTime.utc(
    int.parse(parts[3]),
    months[parts[0]]!,
    int.parse(parts[1]),
    int.parse(hms[0]),
    int.parse(hms[1]),
    int.parse(hms[2]),
  );
}

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

List<int> _hexToBytes(String hex) => [
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
];
