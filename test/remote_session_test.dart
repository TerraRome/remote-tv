import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/drivers/android_tv/protocol/android_tv_message_codec.dart';
import 'package:remote/core/drivers/android_tv/protocol/generated/remotemessage.pb.dart';
import 'package:remote/core/drivers/android_tv/remote/android_tv_remote_session.dart';
import 'package:remote/core/drivers/android_tv/transport/android_tv_transport.dart';
import 'package:remote/core/drivers/driver_exception.dart';

/// Replays the server side of the 6466 handshake with frames captured from a
/// real Mi TV (MiTV-AXSO0). See `test/fixtures/remote_session_vectors.json`.
void main() {
  final vectors =
      jsonDecode(
            File(
              'test/fixtures/remote_session_vectors.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;

  List<Uint8List> serverFrames() => [
    for (final hex in (vectors['server_frames_hex'] as List).cast<String>())
      _bytes(hex),
  ];

  List<Uint8List> clientFrames() => [
    for (final hex in (vectors['client_frames_hex'] as List).cast<String>())
      _bytes(hex),
  ];

  AndroidTvRemoteSession newSession(
    _FakeTransport transport, {
    Duration stageTimeout = const Duration(seconds: 10),
    Duration keepaliveTimeout = const Duration(seconds: 20),
  }) => AndroidTvRemoteSession(
    transport: transport,
    stageTimeout: stageTimeout,
    keepaliveTimeout: keepaliveTimeout,
  );

  group('AndroidTvRemoteSession handshake', () {
    test('reaches ready with the reference frame order', () async {
      final transport = _FakeTransport(responses: serverFrames());
      final session = newSession(transport);

      await session.start(host: 'tv.local', port: 6466);

      expect(session.stage, AndroidTvRemoteStage.ready);
      expect(session.supportedFeatures, 639);
      expect(session.activeFeatures, 615);
      expect(session.model, 'MiTV-AXSO0');
      expect(session.vendor, 'Xiaomi');
      expect(session.isOn, isTrue);

      expect(transport.sentTypes.take(2), [
        'remote_configure',
        'remote_set_active',
      ]);
      await session.close();
    });

    test('client frames are byte-identical to the reference library', () async {
      final transport = _FakeTransport(responses: serverFrames());
      final session = newSession(transport);

      await session.start(host: 'tv.local', port: 6466);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final expected = clientFrames();
      // Compare payloads: `sentRaw` also carries the varint length prefix.
      final sentPayloads = [for (final m in transport.sent) m.writeToBuffer()];
      expect(
        _hex(sentPayloads[0]),
        _hex(expected[0]),
        reason: 'remote_configure reply',
      );
      expect(
        _hex(sentPayloads[1]),
        _hex(expected[1]),
        reason: 'remote_set_active reply',
      );
      await session.close();
    });

    test('configure reply narrows features to what the TV supports', () async {
      final transport = _FakeTransport(responses: serverFrames());
      final session = newSession(transport);
      await session.start(host: 'tv.local', port: 6466);

      final reply = transport.sent.first;
      expect(reply.remoteConfigure.code1, 615);
      expect(reply.remoteConfigure.deviceInfo.packageName, 'atvremote');
      expect(reply.remoteConfigure.deviceInfo.appVersion, '1.0.0');
      expect(reply.remoteConfigure.deviceInfo.unknown1, 1);
      expect(reply.remoteConfigure.deviceInfo.unknown2, '1');
      await session.close();
    });

    test('set_active echoes the active feature set', () async {
      final transport = _FakeTransport(responses: serverFrames());
      final session = newSession(transport);
      await session.start(host: 'tv.local', port: 6466);

      final reply = transport.sent[1];
      expect(reply.remoteSetActive.active, 615);
      await session.close();
    });
  });

  group('AndroidTvRemoteSession pings', () {
    test('answers every ping with the same val1', () async {
      final transport = _FakeTransport(responses: serverFrames());
      final session = newSession(transport);
      await session.start(host: 'tv.local', port: 6466);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      final pings = [
        for (final m in transport.sent)
          if (m.hasRemotePingResponse()) m.remotePingResponse.val1,
      ];
      expect(pings, [1, 2]);
      expect(session.pingsAnswered, 2);
      expect(session.stage, AndroidTvRemoteStage.ready);
      await session.close();
    });

    test('keeps answering pings long after ready', () async {
      final transport = _FakeTransport(responses: serverFrames());
      final session = newSession(transport);
      await session.start(host: 'tv.local', port: 6466);

      // Push five more pings, as a TV would every few seconds.
      for (var val1 = 3; val1 <= 7; val1++) {
        transport.pushServerFrame(
          RemoteMessage(remotePingRequest: RemotePingRequest(val1: val1)),
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));

      // The fixture's own two pings may land after ours; order is not the point,
      // every ping must be answered exactly once.
      final answered = [
        for (final m in transport.sent)
          if (m.hasRemotePingResponse()) m.remotePingResponse.val1,
      ]..sort();
      expect(answered, [1, 2, 3, 4, 5, 6, 7]);
      expect(session.stage, AndroidTvRemoteStage.ready);
      await session.close();
    });
  });

  group('AndroidTvRemoteSession failures', () {
    test('TV closing before any message means pair again', () async {
      final transport = _FakeTransport(
        responses: const [],
        closeAfterDelivery: true,
      );
      final session = newSession(transport);

      await expectLater(
        session.start(host: 'tv.local', port: 6466),
        throwsA(
          isA<DriverPairingRequiredException>().having(
            (e) => e.code,
            'code',
            'PAIRING_REQUIRED',
          ),
        ),
      );
      expect(session.stage, AndroidTvRemoteStage.failed);
      await session.close();
    });

    test('TV closing after a message is a connection error', () async {
      final transport = _FakeTransport(
        responses: serverFrames().sublist(0, 1),
        closeAfterDelivery: true,
      );
      final session = newSession(transport);

      await expectLater(
        session.start(host: 'tv.local', port: 6466),
        throwsA(isA<DriverConnectionException>()),
      );
      await session.close();
    });

    test('no remote_configure times out naming the stage', () async {
      final transport = _FakeTransport(responses: const []);
      final session = newSession(
        transport,
        stageTimeout: const Duration(milliseconds: 80),
      );

      await expectLater(
        session.start(host: 'tv.local', port: 6466),
        throwsA(
          isA<DriverConnectionException>().having(
            (e) => e.message,
            'message',
            contains('No remote_configure'),
          ),
        ),
      );
      await session.close();
    });

    test('no remote_start times out naming the stage', () async {
      final transport = _FakeTransport(responses: serverFrames().sublist(0, 2));
      final session = newSession(
        transport,
        stageTimeout: const Duration(milliseconds: 120),
      );

      await expectLater(
        session.start(host: 'tv.local', port: 6466),
        throwsA(
          isA<DriverConnectionException>().having(
            (e) => e.message,
            'message',
            contains('remote_start'),
          ),
        ),
      );
      await session.close();
    });

    test('remote_error during configuration is surfaced', () async {
      final transport = _FakeTransport(
        responses: [
          serverFrames().first,
          RemoteMessage(remoteError: RemoteError(value: true)).writeToBuffer(),
        ],
      );
      final session = newSession(transport);

      await expectLater(
        session.start(host: 'tv.local', port: 6466),
        throwsA(
          isA<DriverConnectionException>().having(
            (e) => e.message,
            'message',
            contains('error'),
          ),
        ),
      );
      await session.close();
    });

    test('transport error before configure fails the handshake', () async {
      final transport = _FakeTransport(responses: const []);
      final session = newSession(transport);
      final future = session.start(host: 'tv.local', port: 6466);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      transport.failWith(StateError('socket died'));

      await expectLater(
        future,
        throwsA(
          isA<DriverException>().having(
            (e) => e.message,
            'message',
            contains('socket died'),
          ),
        ),
      );
      await session.close();
    });
  });

  group('AndroidTvRemoteSession after ready', () {
    final closed = <DriverException>[];
    setUp(closed.clear);

    Future<AndroidTvRemoteSession> ready(
      _FakeTransport transport, {
      Duration keepaliveTimeout = const Duration(seconds: 20),
    }) async {
      final session = newSession(transport, keepaliveTimeout: keepaliveTimeout)
        ..onClosed = closed.add;
      await session.start(host: 'tv.local', port: 6466);
      return session;
    }

    Future<void> expectDead(AndroidTvRemoteSession session) async {
      expect(closed, [isA<DriverConnectionException>()]);
      expect(session.stage, isNot(AndroidTvRemoteStage.ready));
      await expectLater(
        session.sendKeyCode(3),
        throwsA(isA<DriverConnectionException>()),
      );
    }

    test('a failing connection is reported once', () async {
      final transport = _FakeTransport(responses: serverFrames());
      final session = await ready(transport);

      transport.failWith(StateError('socket died'));
      transport.failWith(StateError('again'));
      await Future<void>.delayed(Duration.zero);

      await expectDead(session);
    });

    test('a closed connection is reported', () async {
      final transport = _FakeTransport(responses: serverFrames());
      final session = await ready(transport);

      await transport.disconnect();
      await Future<void>.delayed(Duration.zero);

      await expectDead(session);
    });

    test('silence is reported', () async {
      final transport = _FakeTransport(responses: serverFrames());
      final session = await ready(
        transport,
        keepaliveTimeout: const Duration(milliseconds: 50),
      );
      expect(session.lastReceivedAt, isNotNull);

      await Future<void>.delayed(const Duration(milliseconds: 200));

      await expectDead(session);
    });

    test('a failed send reaches the caller and ends the session', () async {
      final transport = _FakeTransport(responses: serverFrames());
      final session = await ready(transport);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      transport.sendError = const DriverConnectionException('broken pipe');

      await expectLater(
        session.sendKeyCode(3),
        throwsA(isA<DriverConnectionException>()),
      );

      await expectDead(session);
    });

    test('a failed ping reply is not an unhandled error', () async {
      final transport = _FakeTransport(responses: serverFrames());
      final session = await ready(transport);
      transport.sendError = const DriverConnectionException('broken pipe');

      transport.pushServerFrame(
        RemoteMessage(remotePingRequest: RemotePingRequest(val1: 9)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      await expectDead(session);
    });

    test('closing it ourselves is not reported', () async {
      final transport = _FakeTransport(responses: serverFrames());
      final session = await ready(transport);

      await session.close();

      expect(closed, isEmpty);
    });
  });
}

final class _FakeTransport implements AndroidTvTransport {
  _FakeTransport({List<Uint8List>? responses, this.closeAfterDelivery = false})
    : _responses = responses ?? const [];

  /// Raw RemoteMessage payloads the TV will send, in order.
  final List<Uint8List> _responses;

  /// Close the stream once the whole script has been delivered, as a TV that
  /// rejects our identity would.
  final bool closeAfterDelivery;

  final _incoming = StreamController<Uint8List>.broadcast(sync: true);
  final List<RemoteMessage> sent = [];
  final List<Uint8List> sentRaw = [];

  List<String> get sentTypes => [for (final m in sent) _typeOf(m)];

  /// When set, every send fails with it.
  DriverException? sendError;

  /// Push one more message as if the TV had sent it.
  void pushServerFrame(RemoteMessage message) {
    if (!_incoming.isClosed) {
      _incoming.add(
        AndroidTvMessageCodec().encodeFrame(message.writeToBuffer()),
      );
    }
  }

  void failWith(Object error) {
    if (!_incoming.isClosed) _incoming.addError(error);
  }

  @override
  Future<void> connect(String host, int port) async {
    // The TV speaks first and keeps talking on its own schedule; our replies do
    // not trigger the next frame. Deliver the script on a later turn because the
    // session subscribes to [incomingMessages] only after connect() returns.
    if (_responses.isEmpty) {
      if (closeAfterDelivery) {
        Timer.run(() {
          if (!_incoming.isClosed) _incoming.close();
        });
      }
      return;
    }
    // One frame per turn, like a real stream: the TV does not dump its whole
    // script in a single read, and the session needs a chance to react to
    // remote_start before the pings start arriving.
    var index = 0;
    void pump() {
      if (_incoming.isClosed) return;
      if (index >= _responses.length) {
        if (closeAfterDelivery) _incoming.close();
        return;
      }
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
    if (sendError case final error?) throw error;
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

String _typeOf(RemoteMessage message) {
  if (message.hasRemoteConfigure()) return 'remote_configure';
  if (message.hasRemoteSetActive()) return 'remote_set_active';
  if (message.hasRemoteStart()) return 'remote_start';
  if (message.hasRemotePingRequest()) return 'remote_ping_request';
  if (message.hasRemotePingResponse()) return 'remote_ping_response';
  if (message.hasRemoteError()) return 'remote_error';
  return 'unknown';
}

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List _bytes(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);
