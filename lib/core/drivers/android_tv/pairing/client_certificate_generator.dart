import 'package:basic_utils/basic_utils.dart';

/// Self-signed client certificate parameters, copied verbatim from
/// `androidtvremote2/certificate_generator.py` (v0.3.2):
///
/// ```python
/// key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
/// name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, hostname)])
/// san = x509.SubjectAlternativeName([x509.DNSName(hostname)])
/// basic_constraints = x509.BasicConstraints(ca=True, path_length=0)
/// serial_number(1000)
/// not_valid_before(now)
/// not_valid_after(now + timedelta(days=10 * 365))
/// .add_extension(basic_constraints, False)
/// .add_extension(san, False)
/// .sign(key, hashes.SHA256())
/// ```
final class ClientCertificateGenerator {
  ClientCertificateGenerator._();

  /// Matches `rsa.generate_private_key(key_size=2048)`.
  static const int keySize = 2048;

  /// Matches `serial_number(1000)`.
  static const String serialNumber = '1000';

  /// Matches `timedelta(days=10 * 365)`.
  static const int validityDays = 10 * 365;

  /// Generate a new self-signed certificate.
  ///
  /// [commonName] becomes both the subject CN and the single DNS SAN, exactly
  /// like the reference (`NameOID.COMMON_NAME` + `x509.DNSName(hostname)`).
  static GeneratedCertificate generate(String commonName) {
    final keyPair = CryptoUtils.generateRSAKeyPair(keySize: keySize);
    final privateKey = keyPair.privateKey as RSAPrivateKey;
    final publicKey = keyPair.publicKey as RSAPublicKey;

    final csr = X509Utils.generateRsaCsrPem(
      {'CN': commonName},
      privateKey,
      publicKey,
      san: [commonName],
    );

    final certPem = X509Utils.generateSelfSignedCertificate(
      privateKey,
      csr,
      validityDays,
      sans: [commonName],
      cA: true,
      pathLenConstraint: 0,
      serialNumber: serialNumber,
      notBefore: DateTime.now().toUtc(),
    );

    return GeneratedCertificate(
      certificatePem: certPem,
      privateKeyPem: CryptoUtils.encodeRSAPrivateKeyToPemPkcs1(privateKey),
    );
  }
}

/// PEM pair produced by [ClientCertificateGenerator].
final class GeneratedCertificate {
  /// `-----BEGIN CERTIFICATE-----`
  final String certificatePem;

  /// `-----BEGIN RSA PRIVATE KEY-----` (PKCS#1), same as the reference's
  /// `serialization.PrivateFormat.TraditionalOpenSSL`.
  final String privateKeyPem;

  const GeneratedCertificate({
    required this.certificatePem,
    required this.privateKeyPem,
  });
}
