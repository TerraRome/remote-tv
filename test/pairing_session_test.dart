import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/drivers/android_tv/pairing/android_tv_pairing_session.dart';
import 'package:remote/core/drivers/driver_exception.dart';
import 'package:remote/core/drivers/android_tv/protocol/android_tv_message_codec.dart';
import 'package:remote/core/drivers/android_tv/protocol/generated/polo.pb.dart';
import 'package:remote/core/drivers/android_tv/transport/android_tv_transport.dart';

/// Replays the server side of a pairing handshake with real frames.
///
/// The `normal` frames were captured from a physical B860H V5.0 on 6467 and are
/// regenerated (and cross-checked against the capture) by `tool/gen_vectors.py`.
void main() {
  final vectors =
      jsonDecode(
            File(
              'test/fixtures/pairing_session_vectors.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;

  List<Uint8List> frames(String key) => [
    for (final hex
        in (vectors[key]['server_frames_hex'] as List).cast<String>())
      _bytes(hex),
  ];

  group('AndroidTvPairingSession', () {
    test(
      'normal handshake reaches awaitingCode and sends the reference order',
      () async {
        final transport = _FakeTransport(responses: frames('normal'));
        final session = AndroidTvPairingSession(transport: transport);

        await session.start(host: 'tv.local', port: 6467);

        expect(session.stage, AndroidTvPairingStage.awaitingCode);
        expect(transport.sent, hasLength(3));
        expect(transport.sentTypes, [
          'pairing_request',
          'options',
          'configuration',
        ]);

        final request = transport.sent[0];
        expect(request.protocolVersion, 2);
        expect(request.status, OuterMessage_Status.STATUS_OK);
        expect(request.pairingRequest.serviceName, 'atvremote');
        expect(request.pairingRequest.clientName, 'remote-tv');

        final options = transport.sent[1];
        expect(options.options.preferredRole, Options_RoleType.ROLE_TYPE_INPUT);
        expect(options.options.inputEncodings.single.symbolLength, 6);
        expect(
          options.options.inputEncodings.single.type,
          Options_Encoding_EncodingType.ENCODING_TYPE_HEXADECIMAL,
        );

        final configuration = transport.sent[2];
        expect(
          configuration.configuration.clientRole,
          Options_RoleType.ROLE_TYPE_INPUT,
        );
        expect(
          configuration.configuration.encoding.type,
          Options_Encoding_EncodingType.ENCODING_TYPE_HEXADECIMAL,
        );
        expect(configuration.configuration.encoding.symbolLength, 6);

        await session.close();
      },
    );

    test('a non-OK status aborts the stage that is waiting', () async {
      final transport = _FakeTransport(responses: frames('server_error'));
      final session = AndroidTvPairingSession(transport: transport);

      await expectLater(
        session.start(host: 'tv.local', port: 6467),
        throwsA(
          isA<DriverPairingException>().having(
            (e) => e.message,
            'message',
            allOf(contains('pairing_request_ack'), contains('STATUS_ERROR')),
          ),
        ),
      );
      expect(session.stage, AndroidTvPairingStage.failed);
      await session.close();
    });

    test(
      'a dropped connection mid-handshake names the waiting stage',
      () async {
        final transport = _FakeTransport(
          responses: frames('normal'),
          dropAfter: 1,
        );
        final session = AndroidTvPairingSession(transport: transport);

        await expectLater(
          session.start(host: 'tv.local', port: 6467),
          throwsA(
            isA<DriverPairingException>().having(
              (e) => e.message,
              'message',
              contains('options'),
            ),
          ),
        );
        expect(session.stage, AndroidTvPairingStage.failed);
        await session.close();
      },
    );

    test('a silent TV times out with the stage name', () async {
      final transport = _FakeTransport(responses: const []);
      final session = AndroidTvPairingSession(
        transport: transport,
        stageTimeout: const Duration(milliseconds: 80),
      );

      await expectLater(
        session.start(host: 'tv.local', port: 6467),
        throwsA(
          isA<DriverPairingException>().having(
            (e) => e.message,
            'message',
            contains('No pairing_request_ack'),
          ),
        ),
      );
      await session.close();
    });

    test('timeout on configuration names that stage', () async {
      final transport = _FakeTransport(
        responses: frames('normal').sublist(0, 2),
      );
      final session = AndroidTvPairingSession(
        transport: transport,
        stageTimeout: const Duration(milliseconds: 80),
      );

      await expectLater(
        session.start(host: 'tv.local', port: 6467),
        throwsA(
          isA<DriverPairingException>().having(
            (e) => e.message,
            'message',
            contains('No configuration_ack'),
          ),
        ),
      );
      await session.close();
    });

    test('submitCode is explicitly deferred to T5b', () async {
      final session = AndroidTvPairingSession(transport: _FakeTransport());
      await expectLater(
        session.submitCode('A1B2C3'),
        throwsA(
          isA<DriverNotImplementedException>().having(
            (e) => e.message,
            'message',
            contains('T5b'),
          ),
        ),
      );
    });
  });
}

final class _FakeTransport implements AndroidTvTransport {
  _FakeTransport({List<Uint8List>? responses, this.dropAfter})
    : _responses = responses ?? const [];

  final List<Uint8List> _responses;

  /// Close the stream after this many outbound messages instead of answering.
  final int? dropAfter;

  final _incoming = StreamController<Uint8List>.broadcast(sync: true);
  final List<OuterMessage> sent = [];
  int _sentCount = 0;

  List<String> get sentTypes => [for (final m in sent) _typeOf(m)];

  @override
  Future<void> connect(String host, int port) async {}

  @override
  Future<void> disconnect() async {
    if (!_incoming.isClosed) await _incoming.close();
  }

  @override
  Future<void> send(Uint8List data) async {
    final payloads = AndroidTvMessageCodec().addChunk(data);
    expect(payloads, hasLength(1), reason: 'one frame per send');
    sent.add(OuterMessage.fromBuffer(payloads.single));
    _sentCount++;

    // Deliver on a later turn, like a real socket: the session must not depend
    // on a response arriving synchronously inside `send`.
    await Future<void>.delayed(Duration.zero);
    if (_incoming.isClosed) return;

    final index = _sentCount - 1;
    if (index < _responses.length) {
      // Responses are payloads; the transport stream carries framed bytes.
      _incoming.add(AndroidTvMessageCodec().encodeFrame(_responses[index]));
    }
    if (dropAfter != null && _sentCount >= dropAfter!) {
      await _incoming.close();
    }
  }

  @override
  bool get isConnected => !_incoming.isClosed;

  @override
  Stream<Uint8List> get incomingMessages => _incoming.stream;

  @override
  X509Certificate? get serverCertificate => null;
}

String _typeOf(OuterMessage message) {
  if (message.hasPairingRequest()) return 'pairing_request';
  if (message.hasPairingRequestAck()) return 'pairing_request_ack';
  if (message.hasOptions()) return 'options';
  if (message.hasConfiguration()) return 'configuration';
  if (message.hasConfigurationAck()) return 'configuration_ack';
  if (message.hasSecret()) return 'secret';
  if (message.hasSecretAck()) return 'secret_ack';
  return 'unknown';
}

Uint8List _bytes(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);
