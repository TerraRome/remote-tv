// CLI probe for the full pairing handshake — fast feedback without an APK build.
//
//   dart run tool/pair_probe.dart 192.168.1.2                 # interactive
//   dart run tool/pair_probe.dart 192.168.1.2 A1B2C3          # code on argv
//   dart run tool/pair_probe.dart 192.168.1.2 --wait 300      # longer idle wait
//
// The client certificate is kept in `tool/.probe_cert/` (gitignored) so repeat
// runs — and T6 reconnect — use the same identity the TV paired with. Deleting
// that folder forces a fresh pairing.
import 'dart:io';

import 'package:remote/core/constants/android_tv_constants.dart';
import 'package:remote/core/drivers/android_tv/pairing/android_tv_pairing_session.dart';
import 'package:remote/core/drivers/android_tv/pairing/client_certificate_generator.dart';
import 'package:remote/core/drivers/android_tv/pairing/rsa_public_numbers.dart';
import 'package:remote/core/drivers/android_tv/transport/secure_tls_transport.dart';

final _certDir = Directory('tool/.probe_cert');

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.first.startsWith('-')) {
    stderr.writeln(
      'usage: dart run tool/pair_probe.dart <tv-ip> [code] [--wait <seconds>]\n'
      '  code omitted -> interactive prompt on stdin\n'
      '  --delay <seconds>  wait before connecting, so you can watch the TV',
    );
    exit(64);
  }
  final host = args[0];

  String? typedCode;
  String? codeFile;
  var waitSeconds = AndroidTvConstants.pairingUserTimeout.inSeconds;
  var startDelay = Duration.zero;
  for (var i = 1; i < args.length; i++) {
    if (args[i] == '--wait') {
      waitSeconds = int.parse(args[++i]);
    } else if (args[i] == '--code-file') {
      codeFile = args[++i];
    } else if (args[i] == '--delay') {
      startDelay = Duration(seconds: int.parse(args[++i]));
    } else {
      typedCode = args[i];
    }
  }

  if (startDelay > Duration.zero) {
    stdout.writeln(
      'Starting in ${startDelay.inSeconds}s — WATCH THE TV NOW. '
      'The pairing dialog appears the moment the handshake finishes.',
    );
    for (var left = startDelay.inSeconds; left > 0; left--) {
      stdout.writeln('  ... $left');
      sleep(const Duration(seconds: 1));
    }
  }

  final certificate = _loadOrGenerateCertificate();
  stdout.writeln(
    'client cert: ${_certDir.path}/client_cert.pem '
    '(persistent; delete the folder to re-pair with a new identity)',
  );

  final transport = SecureTlsTransport(
    clientCertificatePem: certificate.certificatePem,
    privateKeyPem: certificate.privateKeyPem,
  );
  final rawFrames = <String>[];
  final session = AndroidTvPairingSession(
    transport: transport,
    clientCertificatePem: certificate.certificatePem,
    stageTimeout: AndroidTvConstants.pairingStageTimeout,
    userTimeout: Duration(seconds: waitSeconds),
    onRawFrame: (payload) => rawFrames.add(_hex(payload)),
  );

  try {
    await session.start(host: host, port: AndroidTvConstants.pairingPort);
    stdout
      ..writeln('---')
      ..writeln('stage: ${session.stage.name}')
      ..writeln()
      ..writeln('KODE BARU SUDAH DI LAYAR TV.')
      ..writeln('Baca 6 simbol hex di layar TV, lalu jalankan:')
      ..writeln('  echo <6-simbol-itu> > /tmp/code.txt')
      ..writeln(
        '(ganti <6-simbol-itu> dengan kode sebenarnya, contoh: echo A3B2C3 > /tmp/code.txt)',
      )
      ..writeln();

    final code =
        typedCode ??
        (codeFile != null
            ? _readValidCode(codeFile, Duration(seconds: waitSeconds))
            : _promptValidCode());
    await session.submitCode(code);

    final serverDer = session.serverCertificateDer;
    if (serverDer == null) {
      throw StateError('TV certificate was not captured');
    }
    // The probe has no Hive box; write the TV cert next to the client cert so
    // T6 experiments can reuse it.
    final serverCertFile = File('${_certDir.path}/server_cert.pem')
      ..writeAsStringSync(certificatePemFromDer(serverDer));

    stdout
      ..writeln('---')
      ..writeln('stage: ${session.stage.name}')
      ..writeln('cert TV tersimpan: ${serverCertFile.path}')
      ..writeln()
      ..writeln('raw server frames (hex):');
    for (final frame in rawFrames) {
      stdout.writeln('  $frame');
    }
    // Hand the last frame to the vector generator as the secret_ack golden.
    if (rawFrames.isNotEmpty) {
      final ackFile = File('${_certDir.path}/secret_ack_frame.hex')
        ..writeAsStringSync(rawFrames.last);
      stdout.writeln('secret_ack frame saved: ${ackFile.path}');
    }
  } catch (error) {
    stderr
      ..writeln('FAILED at stage ${session.stage.name}: $error')
      ..writeln('timedOut: ${session.timedOut}');
    exit(1);
  } finally {
    await session.close();
  }
}

/// Reuse the PEM pair in `tool/.probe_cert/`, generating it only when missing.
({String certificatePem, String privateKeyPem}) _loadOrGenerateCertificate() {
  final certFile = File('${_certDir.path}/client_cert.pem');
  final keyFile = File('${_certDir.path}/client_key.pem');

  if (certFile.existsSync() && keyFile.existsSync()) {
    return (
      certificatePem: certFile.readAsStringSync(),
      privateKeyPem: keyFile.readAsStringSync(),
    );
  }

  stdout.writeln('generating persistent client certificate...');
  final generated = ClientCertificateGenerator.generate(
    AndroidTvConstants.clientName,
  );
  _certDir.createSync(recursive: true);
  certFile.writeAsStringSync(generated.certificatePem);
  keyFile.writeAsStringSync(generated.privateKeyPem);
  return (
    certificatePem: generated.certificatePem,
    privateKeyPem: generated.privateKeyPem,
  );
}

/// Read the code from a file, polling so the probe can be started first and the
/// code dropped in later (the TV shows it only after the handshake).
///
/// Malformed input is discarded and the probe keeps waiting: a typo must not
/// kill a live pairing session.
///
/// [timeout] is the same budget as the session's idle timeout, so the probe never
/// gives up while the session is still alive.
String _readValidCode(String path, Duration timeout) {
  final file = File(path);
  stdout.write('waiting for $path');
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (file.existsSync()) {
      final text = file.readAsStringSync().trim();
      file.deleteSync();
      if (text.isEmpty) continue;
      stdout.writeln(' -> $text');
      if (AndroidTvPairingSession.isValidCode(text)) return text;
      stdout.writeln(
        '   "$text" is not 6 hex symbols; the session is still alive, write the '
        'real code again.',
      );
      stdout.write('waiting for $path');
    }
    stdout.write('.');
    sleep(const Duration(seconds: 1));
  }
  stderr.writeln('\nno code in $path within ${timeout.inMinutes} minutes');
  exit(1);
}

/// Same as [_readValidCode] but on stdin.
String _promptValidCode() {
  while (true) {
    final line = _prompt('code shown on the TV: ');
    if (AndroidTvPairingSession.isValidCode(line)) return line;
    stdout.writeln('"$line" is not 6 hex symbols; try again.');
  }
}

String _prompt(String label) {
  stdout.write(label);
  final line = stdin.readLineSync();
  if (line == null) {
    stderr.writeln('no code on stdin');
    exit(1);
  }
  return line;
}

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
