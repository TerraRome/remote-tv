// CLI probe for the pairing handshake — fast feedback without an APK build.
//
//   dart run tool/pair_probe.dart 192.168.1.2
//
// Generates a throwaway client certificate in memory (the real app stores it in
// flutter_secure_storage, which is unavailable outside Flutter), runs the
// handshake on 6467, prints every message, and stops once the TV is showing the
// pairing code. It never sends a secret: that is T5b.
import 'dart:io';

import 'package:remote/core/constants/android_tv_constants.dart';
import 'package:remote/core/drivers/android_tv/pairing/android_tv_pairing_session.dart';
import 'package:remote/core/drivers/android_tv/pairing/client_certificate_generator.dart';
import 'package:remote/core/drivers/android_tv/transport/secure_tls_transport.dart';

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: dart run tool/pair_probe.dart <tv-ip> [port]');
    exit(64);
  }
  final host = args[0];
  final port = args.length > 1
      ? int.parse(args[1])
      : AndroidTvConstants.pairingPort;

  stdout.writeln('generating throwaway client certificate...');
  final certificate = ClientCertificateGenerator.generate(
    AndroidTvConstants.clientName,
  );

  final transport = SecureTlsTransport(
    clientCertificatePem: certificate.certificatePem,
    privateKeyPem: certificate.privateKeyPem,
  );
  final session = AndroidTvPairingSession(
    transport: transport,
    stageTimeout: AndroidTvConstants.pairingStageTimeout,
  );

  try {
    await session.start(host: host, port: port);
    stdout
      ..writeln('---')
      ..writeln('stage: ${session.stage.name}')
      ..writeln(
        'server cert (DER, ${session.serverCertificateDer?.length} bytes)',
      );
    stdout.writeln('Menunggu konfirmasi: apakah kode muncul di layar TV?');
  } catch (error, stackTrace) {
    stderr
      ..writeln('FAILED at stage ${session.stage.name}: $error')
      ..writeln(stackTrace);
    exit(1);
  } finally {
    await session.close();
  }
}
