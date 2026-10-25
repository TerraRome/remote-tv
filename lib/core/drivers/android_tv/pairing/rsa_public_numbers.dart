import 'dart:convert';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';

/// Wrap raw DER bytes in PEM armour.
///
/// `basic_utils` only parses certificates from PEM, and the TLS layer hands us
/// DER, so this conversion is unavoidable.
String certificatePemFromDer(Uint8List der) {
  final body = base64.encode(der);
  final chunks = <String>[];
  for (var i = 0; i < body.length; i += 64) {
    chunks.add(body.substring(i, (i + 64).clamp(0, body.length)));
  }
  return '-----BEGIN CERTIFICATE-----\n'
      '${chunks.join('\n')}\n'
      '-----END CERTIFICATE-----\n';
}

/// RSA public numbers of an X.509 certificate, in the exact byte encoding that
/// the reference pairing implementation hashes.
///
/// Mirrors `androidtvremote2/pairing.py::_get_modulus_and_exponent` and the
/// subsequent `bytes.fromhex(f"{modulus:X}")` calls:
///
///   h.update(bytes.fromhex(f"{client_modulus:X}"))
///   h.update(bytes.fromhex(f"0{client_exponent:X}"))
///
/// `%X` is uppercase hex with no padding. `bytes.fromhex` needs an even number
/// of digits, so the reference relies on the modulus always having an even hex
/// length (true for any RSA key whose bit length is a multiple of 8) and
/// prefixes the exponent with a literal `0` to force evenness.
final class RsaPublicNumbers {
  final BigInt modulus;
  final BigInt exponent;

  const RsaPublicNumbers({required this.modulus, required this.exponent});

  /// Parse from a PEM certificate (client cert, or a DER cert re-wrapped as PEM).
  factory RsaPublicNumbers.fromCertificatePem(String pem) {
    final x509 = X509Utils.x509CertificateFromPem(pem);
    final keyData = x509.tbsCertificate!.subjectPublicKeyInfo;
    final exponent = keyData.exponent;
    if (exponent == null) {
      throw const FormatException('Certificate public key has no RSA exponent');
    }
    return RsaPublicNumbers(
      modulus: X509Utils.getModulusFromRSAX509Pem(pem),
      exponent: BigInt.from(exponent),
    );
  }

  /// Parse from a DER certificate (what `SSLSocket.peerCertificate` returns).
  factory RsaPublicNumbers.fromCertificateDer(Uint8List der) {
    return RsaPublicNumbers.fromCertificatePem(certificatePemFromDer(der));
  }

  /// `bytes.fromhex(f"{self:X}")` — no padding, as-is.
  Uint8List get modulusBytes => _hexToBytes(modulus.toRadixString(16));

  /// `bytes.fromhex(f"0{self:X}")` — one extra leading nibble.
  Uint8List get exponentBytes => _hexToBytes('0${exponent.toRadixString(16)}');

  static Uint8List _hexToBytes(String hex) {
    final even = hex.length.isEven ? hex : '0$hex';
    final out = Uint8List(even.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(even.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }
}
