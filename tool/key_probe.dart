// CLI probe for key injection — no pairing, uses the stored identity.
//
//   dart run tool/key_probe.dart 192.168.1.5 volumeUp volumeDown
//   dart run tool/key_probe.dart 192.168.1.5 --hold 10 home back
//
// Connects on 6466, completes the handshake, then sends the named buttons in
// order with a 1 s gap, printing every message.
import 'dart:async';
import 'dart:io';

import 'package:remote/core/constants/android_tv_constants.dart';
import 'package:remote/core/drivers/android_tv/remote/android_tv_remote_session.dart';
import 'package:remote/core/drivers/android_tv/transport/secure_tls_transport.dart';
import 'package:remote/core/enums/remote_command.dart';

final _certDir = Directory('tool/.probe_cert');

/// Accepted button names (case-insensitive) and their aliases.
const _aliases = <String, RemoteCommand>{
  'power': RemoteCommand.power,
  'volumeup': RemoteCommand.volumeUp,
  'volume_up': RemoteCommand.volumeUp,
  'volup': RemoteCommand.volumeUp,
  'vol+': RemoteCommand.volumeUp,
  'volumedown': RemoteCommand.volumeDown,
  'volume_down': RemoteCommand.volumeDown,
  'voldown': RemoteCommand.volumeDown,
  'vol-': RemoteCommand.volumeDown,
  'mute': RemoteCommand.mute,
  'channelup': RemoteCommand.channelUp,
  'channel_up': RemoteCommand.channelUp,
  'chup': RemoteCommand.channelUp,
  'ch+': RemoteCommand.channelUp,
  'channeldown': RemoteCommand.channelDown,
  'channel_down': RemoteCommand.channelDown,
  'chdown': RemoteCommand.channelDown,
  'ch-': RemoteCommand.channelDown,
  'up': RemoteCommand.up,
  'down': RemoteCommand.down,
  'left': RemoteCommand.left,
  'right': RemoteCommand.right,
  'ok': RemoteCommand.ok,
  'center': RemoteCommand.ok,
  'enter': RemoteCommand.ok,
  'back': RemoteCommand.back,
  'home': RemoteCommand.home,
};

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.first.startsWith('-')) {
    stderr.writeln(
      'usage: dart run tool/key_probe.dart <tv-ip> <BUTTON>... [--hold <s>]\n'
      '  buttons: ${_aliases.keys.where((k) => !k.contains('_') && !k.contains('+') && !k.contains('-')).join(', ')}',
    );
    exit(64);
  }
  final host = args[0];
  var holdSeconds = 0;
  final commands = <RemoteCommand>[];
  for (var i = 1; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--hold') {
      holdSeconds = int.parse(args[++i]);
      continue;
    }
    final command = _aliases[arg.toLowerCase()];
    if (command == null) {
      stderr.writeln('unknown button "$arg"');
      exit(64);
    }
    commands.add(command);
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
    stdout.writeln('stage: ${session.stage.name}');

    for (final command in commands) {
      stdout.writeln('sending ${command.name}');
      await session.sendKey(command);
      await Future<void>.delayed(const Duration(seconds: 1));
    }

    if (holdSeconds > 0) {
      stdout.writeln('holding ${holdSeconds}s to watch pings');
      for (var left = holdSeconds; left > 0; left -= 5) {
        await Future<void>.delayed(const Duration(seconds: 5));
        stdout.writeln(
          '  t+${holdSeconds - left + 5}s pingsAnswered=${session.pingsAnswered} '
          'stage=${session.stage.name}',
        );
      }
    }

    stdout.writeln(
      'RESULT: sent=${commands.length} stage=${session.stage.name} '
      'pingsAnswered=${session.pingsAnswered}',
    );
  } catch (error) {
    stderr.writeln('FAILED at stage ${session.stage.name}: $error');
    exit(1);
  } finally {
    await session.close();
  }
}
