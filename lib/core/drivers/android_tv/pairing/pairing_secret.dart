import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'rsa_public_numbers.dart';

/// Computes the pairing secret exactly as the reference implementation does.
///
/// Mirrors `androidtvremote2/pairing.py::async_finish_pairing`:
///
/// ```python
/// h = hashlib.sha256()
/// h.update(bytes.fromhex(f"{client_modulus:X}"))
/// h.update(bytes.fromhex(f"0{client_exponent:X}"))
/// h.update(bytes.fromhex(f"{server_modulus:X}"))
/// h.update(bytes.fromhex(f"0{server_exponent:X}"))
/// h.update(bytes.fromhex(pairing_code[2:]))
/// hash_result = h.digest()
/// ```
///
/// Repeated `update()` is equivalent to hashing the concatenation, so the
/// segments are concatenated and hashed once.
///
/// Pure: no I/O, no clock, no randomness.
final class PairingSecret {
  PairingSecret._();

  /// SHA-256 over both RSA public keys and the last 4 hex digits of [code].
  ///
  /// [clientCertificatePem] is the app's own client certificate.
  /// [serverCertificateDer] is the DER cert the TV presented during the TLS
  /// handshake (`SSLSocket.peerCertificate`).
  static Uint8List compute({
    required String clientCertificatePem,
    required Uint8List serverCertificateDer,
    required String code,
  }) {
    if (code.length != 6) {
      throw ArgumentError.value(code, 'code', 'Pairing code must be 6 symbols');
    }
    final client = RsaPublicNumbers.fromCertificatePem(clientCertificatePem);
    final server = RsaPublicNumbers.fromCertificateDer(serverCertificateDer);

    final input = BytesBuilder(copy: false)
      ..add(client.modulusBytes)
      ..add(client.exponentBytes)
      ..add(server.modulusBytes)
      ..add(server.exponentBytes)
      ..add(_hexToBytes(code.substring(2)));

    return Uint8List.fromList(sha256.convert(input.takeBytes()).bytes);
  }

  /// The TV prefixes the displayed code with the first digest byte; the
  /// reference rejects the code when they disagree.
  static bool matchesCodePrefix(Uint8List secret, String code) {
    return secret.first == int.parse(code.substring(0, 2), radix: 16);
  }

  static Uint8List _hexToBytes(String hex) {
    if (hex.length.isOdd) {
      throw ArgumentError.value(hex, 'hex', 'Odd number of hex digits');
    }
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }
}
