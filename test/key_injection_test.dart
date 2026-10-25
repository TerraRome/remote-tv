import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/drivers/android_tv/android_keycodes.dart';
import 'package:remote/core/drivers/android_tv/protocol/android_tv_message_codec.dart';
import 'package:remote/core/drivers/android_tv/protocol/generated/remotemessage.pb.dart';
import 'package:remote/core/drivers/android_tv/remote/android_tv_remote_session.dart';
import 'package:remote/core/drivers/android_tv/transport/android_tv_transport.dart';
import 'package:remote/core/drivers/driver_exception.dart';
import 'package:remote/core/enums/remote_command.dart';

/// Key-injection goldens produced by the reference library:
/// `androidtvremote2` v0.3.2 `remote.py::send_key_command`, via
/// `tool/gen_vectors.py`. Regenerate with that script — never hand-edit.
void main() {
  final keyVectors =
      jsonDecode(File('test/fixtures/key_vectors.json').readAsStringSync())
          as Map<String, dynamic>;
  final remoteVectors =
      jsonDecode(
            File(
              'test/fixtures/remote_session_vectors.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;

  final vectors = (keyVectors['vectors'] as List).cast<Map<String, dynamic>>();

  RemoteCommand commandFor(String name) =>
      RemoteCommand.values.firstWhere((c) => c.name == name);

  Future<_FakeTransport> readyTransport() async {
    final transport = _FakeTransport(
      responses: [
        for (final hex in (remoteVectors['server_frames_hex'] as List))
          _bytes(hex as String),
      ],
    );
    final session = AndroidTvRemoteSession(transport: transport);
    await session.start(host: 'tv.local', port: 6466);
    transport.session = session;
    return transport;
  }

  group('key vectors', () {
    test('cover exactly the 13 MVP buttons', () {
      expect(vectors, hasLength(13));
      expect(vectors.map((v) => v['command']).toSet(), {
        'power',
        'volumeUp',
        'volumeDown',
        'mute',
        'channelUp',
        'channelDown',
        'up',
        'down',
        'left',
        'right',
        'ok',
        'back',
        'home',
      });
    });

    test('direction is SHORT (3) for every button', () {
      expect(keyVectors['direction_short'], 3);
      for (final vector in vectors) {
        expect(vector['direction'], 3, reason: '${vector['command']}');
      }
    });

    for (final vector in vectors) {
      final command = vector['command'] as String;
      test('$command frame is byte-identical to the reference', () async {
        final transport = await readyTransport();
        final session = transport.session!;
        final before = transport.sentRaw.length;

        await session.sendKey(commandFor(command));

        expect(transport.sentRaw, hasLength(before + 1));
        final frame = transport.sentRaw.last;
        expect(_hex(frame), vector['frame_hex'], reason: 'framed $command');
        // And the payload inside it.
        final payload = AndroidTvMessageCodec().addChunk(frame).single;
        expect(_hex(payload), vector['message_hex']);

        final message = RemoteMessage.fromBuffer(payload);
        expect(message.hasRemoteKeyInject(), isTrue);
        expect(message.remoteKeyInject.keyCode.value, vector['key_code']);
        expect(message.remoteKeyInject.direction, RemoteDirection.SHORT);

        await session.close();
      });
    }
  });

  group('android_keycodes.dart', () {
    test('maps every MVP command to the reference key code', () {
      for (final vector in vectors) {
        final command = commandFor(vector['command'] as String);
        expect(
          remoteCommandToAndroidKeyCode(command),
          vector['key_code'],
          reason: '${vector['command']} -> ${vector['key_name']}',
        );
      }
    });
  });

  group('AndroidTvRemoteSession.sendKey', () {
    test('refuses to send before the session is ready', () async {
      final transport = _FakeTransport(responses: const []);
      final session = AndroidTvRemoteSession(
        transport: transport,
        stageTimeout: const Duration(milliseconds: 50),
      );
      await expectLater(
        session.sendKey(RemoteCommand.home),
        throwsA(
          isA<DriverConnectionException>().having(
            (e) => e.message,
            'message',
            contains('idle'),
          ),
        ),
      );
      expect(transport.sentRaw, isEmpty);
      await session.close();
    });

    test('refuses to send after the session failed', () async {
      final transport = _FakeTransport(responses: const []);
      final session = AndroidTvRemoteSession(
        transport: transport,
        stageTimeout: const Duration(milliseconds: 50),
      );
      await expectLater(
        session.start(host: 'tv.local', port: 6466),
        throwsA(isA<DriverException>()),
      );
      await expectLater(
        session.sendKey(RemoteCommand.power),
        throwsA(
          isA<DriverConnectionException>().having(
            (e) => e.message,
            'message',
            contains('failed'),
          ),
        ),
      );
      await session.close();
    });

    test('one tap is exactly one key_inject message', () async {
      final transport = await readyTransport();
      final session = transport.session!;
      final before = transport.sent.length;

      await session.sendKey(RemoteCommand.ok);

      final keyMessages = [
        for (final m in transport.sent.skip(before))
          if (m.hasRemoteKeyInject()) m,
      ];
      expect(keyMessages, hasLength(1), reason: 'no START_LONG/END_LONG pair');
      await session.close();
    });

    test('sends still work while pings keep arriving', () async {
      final transport = await readyTransport();
      final session = transport.session!;

      transport.pushServerFrame(
        RemoteMessage(remotePingRequest: RemotePingRequest(val1: 42)),
      );
      await session.sendKey(RemoteCommand.down);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(
        transport.sent
            .where((m) => m.hasRemotePingResponse())
            .map((m) => m.remotePingResponse.val1),
        contains(42),
      );
      expect(session.stage, AndroidTvRemoteStage.ready);
      await session.close();
    });
  });
}

final class _FakeTransport implements AndroidTvTransport {
  _FakeTransport({required List<Uint8List> responses}) : _responses = responses;

  final List<Uint8List> _responses;
  final _incoming = StreamController<Uint8List>.broadcast(sync: true);
  final List<RemoteMessage> sent = [];
  final List<Uint8List> sentRaw = [];

  AndroidTvRemoteSession? session;

  void pushServerFrame(RemoteMessage message) {
    if (!_incoming.isClosed) {
      _incoming.add(
        AndroidTvMessageCodec().encodeFrame(message.writeToBuffer()),
      );
    }
  }

  @override
  Future<void> connect(String host, int port) async {
    if (_responses.isEmpty) return;
    var index = 0;
    void pump() {
      if (_incoming.isClosed || index >= _responses.length) return;
      _incoming.add(AndroidTvMessageCodec().encodeFrame(_responses[index++]));
      Timer.run(pump);
    }

    Timer.run(pump);
  }

  @override
  Future<void> disconnect() async {
    if (!_incoming.isClosed) await _incoming.close();
  }

  @override
  Future<void> send(Uint8List data) async {
    sentRaw.add(data);
    final payloads = AndroidTvMessageCodec().addChunk(data);
    expect(payloads, hasLength(1), reason: 'one frame per send');
    sent.add(RemoteMessage.fromBuffer(payloads.single));
  }

  @override
  bool get isConnected => !_incoming.isClosed;

  @override
  Uint8List? get serverCertificateDer => null;

  @override
  Stream<Uint8List> get incomingMessages => _incoming.stream;
}

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List _bytes(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);
