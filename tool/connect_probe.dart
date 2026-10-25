// CLI probe for the 6466 reconnect path — no pairing involved.
//
//   dart run tool/connect_probe.dart 192.168.1.5
//   dart run tool/connect_probe.dart 192.168.1.5 --hold 60
//
// Uses the identity already paired with the TV (`tool/.probe_cert/`), completes
// the remote_configure / remote_set_active / remote_start handshake, then holds
// the connection open while answering pings, like the app does.
import 'dart:async';
import 'dart:io';

import 'package:remote/core/constants/android_tv_constants.dart';
import 'package:remote/core/drivers/android_tv/remote/android_tv_remote_session.dart';
import 'package:remote/core/drivers/android_tv/transport/secure_tls_transport.dart';

final _certDir = Directory('tool/.probe_cert');

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.first.startsWith('-')) {
    stderr.writeln(
      'usage: dart run tool/connect_probe.dart <tv-ip> [--hold <seconds>]',
    );
    exit(64);
  }
  final host = args[0];
  var holdSeconds = 60;
  for (var i = 1; i < args.length; i++) {
    if (args[i] == '--hold') holdSeconds = int.parse(args[++i]);
  }

  final certFile = File('${_certDir.path}/client_cert.pem');
  final keyFile = File('${_certDir.path}/client_key.pem');
  if (!certFile.existsSync() || !keyFile.existsSync()) {
    stderr.writeln(
      'no client certificate in ${_certDir.path}; run tool/pair_probe.dart first',
    );
    exit(66);
  }

  final transport = SecureTlsTransport(
    clientCertificatePem: certFile.readAsStringSync(),
    privateKeyPem: keyFile.readAsStringSync(),
  );
  final session = AndroidTvRemoteSession(
    transport: transport,
    stageTimeout: AndroidTvConstants.remoteStageTimeout,
    keepaliveTimeout: AndroidTvConstants.remoteKeepaliveTimeout,
    onMessage: (direction, description) {
      stdout.writeln('  $direction $description');
    },
  );

  try {
    stdout.writeln('connecting to $host:${AndroidTvConstants.remotePort}');
    await session.start(host: host, port: AndroidTvConstants.remotePort);
    stdout
      ..writeln('---')
      ..writeln('stage: ${session.stage.name}')
      ..writeln('model: ${session.model} / ${session.vendor}')
      ..writeln(
        'supported=0x${session.supportedFeatures.toRadixString(16)} '
        'active=0x${session.activeFeatures.toRadixString(16)}',
      )
      ..writeln('isOn: ${session.isOn}')
      ..writeln('READY — holding for ${holdSeconds}s, answering pings');
    for (var left = holdSeconds; left > 0; left -= 5) {
      await Future<void>.delayed(const Duration(seconds: 5));
      stdout.writeln(
        '  t+${holdSeconds - left + 5}s pingsAnswered=${session.pingsAnswered} '
        'stage=${session.stage.name}',
      );
    }
    stdout
      ..writeln('---')
      ..writeln(
        'RESULT: stage=${session.stage.name} '
        'pingsAnswered=${session.pingsAnswered}',
      );
  } catch (error) {
    stderr.writeln('FAILED at stage ${session.stage.name}: $error');
    exit(1);
  } finally {
    await session.close();
  }
}
