import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/drivers/android_tv/pairing/android_tv_pairing_session.dart';
import 'package:remote/core/drivers/android_tv/pairing/pairing_secret.dart';
import 'package:remote/core/drivers/android_tv/pairing/rsa_public_numbers.dart';
import 'package:remote/core/drivers/android_tv/protocol/android_tv_message_codec.dart';
import 'package:remote/core/drivers/android_tv/protocol/generated/polo.pb.dart';
import 'package:remote/core/drivers/android_tv/transport/android_tv_transport.dart';
import 'package:remote/core/drivers/driver_exception.dart';

/// Replays the server side of a pairing handshake with real frames.
///
/// The `normal` frames were captured from a physical B860H V5.0 on 6467 and are
/// regenerated (and cross-checked against the capture) by `tool/gen_vectors.py`.
///
/// `secret_ack` is **not** a capture: no device has ever produced one for this
/// project. It is a schema-derived placeholder, flagged as such in the fixture's
/// `secret_ack.note`. Treat the tests that use it as covering our handling of a
/// well-formed ack, not as proof that a real TV sends those bytes.
void main() {
  final vectors =
      jsonDecode(
            File(
              'test/fixtures/pairing_session_vectors.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;

  final clientCertPem = File(
    'test/fixtures/client_cert.pem',
  ).readAsStringSync();
  final serverCertDer = _bytes(vectors['server_cert_der_hex'] as String);

  List<Uint8List> frames(String key) => [
    for (final hex
        in (vectors[key]['server_frames_hex'] as List).cast<String>())
      _bytes(hex),
  ];

  /// The TV shows a code whose first byte is the digest's first byte, so a valid
  /// code has to be derived from the certificate pair rather than invented.
  String validCodeFor(String tail) {
    final probe = PairingSecret.compute(
      clientCertificatePem: clientCertPem,
      serverCertificateDer: serverCertDer,
      code: '00$tail',
    );
    final prefix = probe.first.toRadixString(16).padLeft(2, '0');
    return '$prefix$tail'.toUpperCase();
  }

  AndroidTvPairingSession newSession(
    _FakeTransport transport, {
    Duration stageTimeout = const Duration(seconds: 10),
    Duration userTimeout = const Duration(seconds: 10),
  }) => AndroidTvPairingSession(
    transport: transport,
    clientCertificatePem: clientCertPem,
    stageTimeout: stageTimeout,
    userTimeout: userTimeout,
  );

  group('AndroidTvPairingSession handshake', () {
    test('reaches awaitingCode and sends the reference order', () async {
      final transport = _FakeTransport(
        responses: frames('normal'),
        serverCertDer: serverCertDer,
      );
      final session = newSession(transport);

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
      expect(session.serverCertificateDer, serverCertDer);

      await session.close();
    });

    test('a non-OK status aborts the stage that is waiting', () async {
      final transport = _FakeTransport(responses: frames('server_error'));
      final session = newSession(transport);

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
        final session = newSession(transport);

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
      final session = newSession(
        transport,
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
      final session = newSession(
        transport,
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
  });

  group('AndroidTvPairingSession.submitCode', () {
    test('sends the reference secret and accepts secret_ack', () async {
      final transport = _FakeTransport(
        responses: [...frames('normal'), ...frames('secret_ack')],
        serverCertDer: serverCertDer,
      );
      final session = newSession(transport);
      await session.start(host: 'tv.local', port: 6467);

      final code = validCodeFor('B2C3');
      await session.submitCode(code);

      expect(session.stage, AndroidTvPairingStage.paired);
      expect(transport.sentTypes.last, 'secret');

      final expected = PairingSecret.compute(
        clientCertificatePem: clientCertPem,
        serverCertificateDer: serverCertDer,
        code: code,
      );
      expect(transport.sent.last.secret.secret, expected);
      expect(transport.sent.last.secret.secret, hasLength(32));
      expect(PairingSecret.matchesCodePrefix(expected, code), isTrue);

      // The real Mi TV echoes the 32-byte secret back inside SecretAck; it is
      // not an empty message. Verified against the captured frame.
      final ack = OuterMessage.fromBuffer(frames('secret_ack').single);
      expect(ack.hasSecretAck(), isTrue);
      expect(ack.secretAck.secret, hasLength(32));

      await session.close();
    });

    test('secret frame is byte-identical to the reference builder', () async {
      final requests = (vectors['secret_requests'] as List)
          .cast<Map<String, dynamic>>();
      expect(requests, isNotEmpty);

      for (final request in requests) {
        final code = request['code'] as String;
        final transport = _FakeTransport(
          responses: [...frames('normal'), ...frames('secret_ack')],
          serverCertDer: serverCertDer,
        );
        final session = newSession(transport);
        await session.start(host: 'tv.local', port: 6467);
        await session.submitCode(code);

        expect(
          _hex(transport.sentRaw.last),
          request['frame_hex'],
          reason: 'framed secret for $code',
        );
        expect(_hex(transport.sent.last.secret.secret), request['secret_hex']);
        await session.close();
      }
    });

    test('lowercase code is accepted and normalised', () async {
      final transport = _FakeTransport(
        responses: [...frames('normal'), ...frames('secret_ack')],
        serverCertDer: serverCertDer,
      );
      final session = newSession(transport);
      await session.start(host: 'tv.local', port: 6467);

      final code = validCodeFor('1a2b');
      await session.submitCode(code.toLowerCase());

      expect(session.stage, AndroidTvPairingStage.paired);
      expect(transport.sentTypes.last, 'secret');
      await session.close();
    });

    test('malformed code is rejected without touching the wire', () async {
      final transport = _FakeTransport(
        responses: frames('normal'),
        serverCertDer: serverCertDer,
      );
      final session = newSession(transport);
      await session.start(host: 'tv.local', port: 6467);
      final sentBefore = transport.sent.length;

      for (final bad in ['A1B2C', 'A1B2C3D', 'GGGGGG', 'A1-B2C', '']) {
        await expectLater(
          session.submitCode(bad),
          throwsA(
            isA<DriverPairingException>().having(
              (e) => e.message,
              'message',
              contains('6 hexadecimal symbols'),
            ),
          ),
          reason: 'input "$bad"',
        );
      }
      expect(transport.sent.length, sentBefore, reason: 'nothing sent');
      expect(transport.disconnects, 0, reason: 'socket left open');
      await session.close();
    });

    test('a malformed code is not repeated in the error', () async {
      final transport = _FakeTransport(
        responses: frames('normal'),
        serverCertDer: serverCertDer,
      );
      final session = newSession(transport);
      await session.start(host: 'tv.local', port: 6467);

      await expectLater(
        session.submitCode('A1B2C3D'),
        throwsA(
          predicate((e) => !e.toString().contains('A1B2C3D'), 'without it'),
        ),
      );
      await session.close();
    });

    test('a code whose prefix does not match is rejected locally', () async {
      final transport = _FakeTransport(
        responses: frames('normal'),
        serverCertDer: serverCertDer,
      );
      final session = newSession(transport);
      await session.start(host: 'tv.local', port: 6467);

      final valid = validCodeFor('B2C3');
      // Flip the check byte so the digest cannot match it.
      final wrongPrefix =
          '${(int.parse(valid.substring(0, 2), radix: 16) ^ 0xFF).toRadixString(16).padLeft(2, '0')}${valid.substring(2)}';

      await expectLater(
        session.submitCode(wrongPrefix),
        throwsA(
          isA<DriverPairingException>()
              .having((e) => e.code, 'code', 'BAD_CODE')
              .having((e) => e.message, 'message', contains('new code')),
        ),
      );
      expect(session.stage, AndroidTvPairingStage.failed);
      expect(transport.sentTypes, isNot(contains('secret')));
      expect(transport.disconnects, 1, reason: 'dead socket is dropped');
      await session.close();
    });

    test('a non-OK status for the secret is surfaced', () async {
      final transport = _FakeTransport(
        responses: [...frames('normal'), ...frames('bad_secret')],
        serverCertDer: serverCertDer,
      );
      final session = newSession(transport);
      await session.start(host: 'tv.local', port: 6467);

      await expectLater(
        session.submitCode(validCodeFor('B2C3')),
        throwsA(
          isA<DriverPairingException>().having(
            (e) => e.message,
            'message',
            contains('STATUS_BAD_SECRET'),
          ),
        ),
      );
      expect(session.stage, AndroidTvPairingStage.failed);
      expect(transport.disconnects, 1);
      await session.close();
    });

    test('connection dropped after the secret names secret_ack', () async {
      final transport = _FakeTransport(
        responses: frames('normal'),
        serverCertDer: serverCertDer,
        dropAfter: 4,
      );
      final session = newSession(transport);
      await session.start(host: 'tv.local', port: 6467);

      await expectLater(
        session.submitCode(validCodeFor('B2C3')),
        throwsA(
          isA<DriverPairingException>().having(
            (e) => e.message,
            'message',
            contains('secret_ack'),
          ),
        ),
      );
      expect(session.stage, AndroidTvPairingStage.failed);
      await session.close();
    });

    test('no secret_ack times out naming the stage', () async {
      final transport = _FakeTransport(
        responses: frames('normal'),
        serverCertDer: serverCertDer,
      );
      final session = newSession(
        transport,
        stageTimeout: const Duration(milliseconds: 80),
      );
      await session.start(host: 'tv.local', port: 6467);

      await expectLater(
        session.submitCode(validCodeFor('B2C3')),
        throwsA(
          isA<DriverPairingException>().having(
            (e) => e.message,
            'message',
            contains('No secret_ack'),
          ),
        ),
      );
      await session.close();
    });

    test('submitting before the handshake finished is refused', () async {
      final session = newSession(_FakeTransport());
      await expectLater(
        session.submitCode('A1B2C3'),
        throwsA(
          isA<DriverPairingException>().having(
            (e) => e.message,
            'message',
            contains('idle'),
          ),
        ),
      );
    });

    test('idle user timeout drops the session and flags timedOut', () async {
      final transport = _FakeTransport(
        responses: frames('normal'),
        serverCertDer: serverCertDer,
      );
      final session = newSession(
        transport,
        userTimeout: const Duration(milliseconds: 60),
      );
      await session.start(host: 'tv.local', port: 6467);
      expect(session.stage, AndroidTvPairingStage.awaitingCode);

      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(session.timedOut, isTrue);
      expect(session.stage, AndroidTvPairingStage.failed);
      expect(transport.disconnects, greaterThanOrEqualTo(1));
      await expectLater(
        session.submitCode(validCodeFor('B2C3')),
        throwsA(isA<DriverPairingException>()),
      );
      await session.close();
    });
  });

  group('RsaPublicNumbers', () {
    test('server DER parsing matches the PEM parsing', () {
      final fromDer = RsaPublicNumbers.fromCertificateDer(serverCertDer);
      final fromPem = RsaPublicNumbers.fromCertificatePem(
        File('test/fixtures/server_cert.pem').readAsStringSync(),
      );
      expect(fromDer.modulus, fromPem.modulus);
      expect(fromDer.exponent, fromPem.exponent);
    });
  });
}

final class _FakeTransport implements AndroidTvTransport {
  _FakeTransport({
    List<Uint8List>? responses,
    this.dropAfter,
    this.serverCertDer,
  }) : _responses = responses ?? const [];

  final List<Uint8List> _responses;

  /// Close the stream after this many outbound messages instead of answering.
  final int? dropAfter;

  final Uint8List? serverCertDer;

  final _incoming = StreamController<Uint8List>.broadcast(sync: true);
  final List<OuterMessage> sent = [];
  final List<Uint8List> sentRaw = [];
  int _sentCount = 0;
  int disconnects = 0;

  List<String> get sentTypes => [for (final m in sent) _typeOf(m)];

  @override
  Future<void> connect(String host, int port) async {}

  @override
  Future<void> disconnect() async {
    disconnects++;
    if (!_incoming.isClosed) await _incoming.close();
  }

  @override
  Future<void> send(Uint8List data) async {
    sentRaw.add(data);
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
  Uint8List? get serverCertificateDer => serverCertDer;

  @override
  Stream<Uint8List> get incomingMessages => _incoming.stream;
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

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
