import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/drivers/android_tv/pairing/client_certificate_generator.dart';
import 'package:remote/core/drivers/android_tv/transport/tv_mac_probe.dart';

void main() {
  test('reads the MAC from a TV that demands a client certificate', () async {
    final identity = ClientCertificateGenerator.generate(
      'atvremote/x/x/x/20:72:A9:51:33:26',
    );
    final context = SecurityContext(withTrustedRoots: false)
      ..useCertificateChainBytes(utf8.encode(identity.certificatePem))
      ..usePrivateKeyBytes(utf8.encode(identity.privateKeyPem));
    final server = await SecureServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
      context,
      requestClientCertificate: true,
      requireClientCertificate: true,
    );
    final received = <int>[];
    server.listen(
      (socket) => socket.listen(received.addAll, onError: (_) {}),
      onError: (_) {},
    );
    addTearDown(server.close);

    final probe = TvMacProbe.forTest(port: server.port);

    expect(await probe.read('127.0.0.1'), '20:72:a9:51:33:26');
    expect(received, isEmpty);
  });

  test('gives up on a silent peer, and returns null when refused', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((_) {});
    final port = server.port;
    final probe = TvMacProbe.forTest(
      port: port,
      timeout: const Duration(milliseconds: 300),
    );

    expect(await probe.read('127.0.0.1'), isNull);
    await server.close();
    expect(await probe.read('127.0.0.1'), isNull);
  });
}
