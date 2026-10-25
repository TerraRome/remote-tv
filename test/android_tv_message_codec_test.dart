import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/drivers/android_tv/protocol/android_tv_message_codec.dart';
import 'package:remote/core/drivers/android_tv/protocol/generated/polo.pb.dart';
import 'package:remote/core/drivers/android_tv/protocol/generated/remotemessage.pb.dart';

/// Golden vectors in `test/fixtures/protocol_vectors.json` are produced by
/// `tool/gen_vectors.py` from the reference implementation (androidtvremote2
/// v0.3.2). Nothing here is hand-written wire data.
void main() {
  final fixtures =
      jsonDecode(File('test/fixtures/protocol_vectors.json').readAsStringSync())
          as Map<String, dynamic>;

  Uint8List hexToBytes(String hex) => Uint8List.fromList([
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ]);

  String bytesToHex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  List<Map<String, dynamic>> entries(String key) =>
      (fixtures[key] as List).cast<Map<String, dynamic>>();

  group('framing', () {
    test('varint 127 encodes as single-byte length prefix', () {
      final codec = AndroidTvMessageCodec();
      final vector = entries(
        'framing',
      ).firstWhere((v) => v['name'] == 'varint_127');
      expect(
        bytesToHex(codec.encodeFrame(hexToBytes(vector['message_hex']))),
        vector['frame_hex'],
      );
    });

    test('varint 128 encodes as two-byte length prefix', () {
      final codec = AndroidTvMessageCodec();
      final vector = entries(
        'framing',
      ).firstWhere((v) => v['name'] == 'varint_128');
      final frame = codec.encodeFrame(hexToBytes(vector['message_hex']));
      expect(bytesToHex(frame), vector['frame_hex']);
      expect(frame.sublist(0, 2), [0x80, 0x01]);
    });

    test('empty message frames as a zero length prefix', () {
      final codec = AndroidTvMessageCodec();
      expect(codec.encodeFrame(const []), [0x00]);
      expect(codec.addChunk(const [0x00]), [Uint8List(0)]);
    });
  });

  group('stream decoding', () {
    for (final stream in entries('streams')) {
      test(stream['name'] as String, () {
        final codec = AndroidTvMessageCodec();
        final expected = (stream['expected_frames_hex'] as List)
            .map((h) => bytesToHex(hexToBytes(h as String)))
            .toList();
        final received = <String>[];
        for (final chunk in stream['chunks_hex'] as List) {
          received.addAll(
            codec.addChunk(hexToBytes(chunk as String)).map(bytesToHex),
          );
        }
        expect(received, expected);
      });
    }

    test('truncated message yields nothing until the tail arrives', () {
      final codec = AndroidTvMessageCodec();
      final stream = entries(
        'streams',
      ).firstWhere((s) => s['name'] == 'truncated_message');
      final chunks = (stream['chunks_hex'] as List).cast<String>();
      expect(codec.addChunk(hexToBytes(chunks.first)), isEmpty);
      expect(codec.addChunk(hexToBytes(chunks[1])), isEmpty);
      expect(codec.addChunk(hexToBytes(chunks[2])), hasLength(1));
    });

    test('byte-at-a-time delivery reconstructs the frame', () {
      final codec = AndroidTvMessageCodec();
      final vector = entries(
        'framing',
      ).firstWhere((v) => v['name'] == 'varint_128');
      final frame = hexToBytes(vector['frame_hex'] as String);
      final received = <Uint8List>[];
      for (final byte in frame) {
        received.addAll(codec.addChunk([byte]));
      }
      expect(received, hasLength(1));
      expect(bytesToHex(received.single), vector['message_hex']);
    });

    test('oversized length prefix throws and clears the buffer', () {
      final codec = AndroidTvMessageCodec();
      // 0x80 0x80 0x80 0x04 = 8388608 bytes, above the 1 MB cap.
      expect(
        () => codec.addChunk([0x80, 0x80, 0x80, 0x04]),
        throwsFormatException,
      );
      // Buffer was reset, so a valid frame still decodes afterwards.
      expect(codec.addChunk([0x00]), hasLength(1));
    });
  });

  group('generated protobuf matches reference vectors', () {
    for (final vector in entries('pairing_messages')) {
      test('${vector['name']} round-trips through OuterMessage', () {
        final bytes = hexToBytes(vector['message_hex'] as String);
        final decoded = OuterMessage.fromBuffer(bytes);
        expect(bytesToHex(decoded.writeToBuffer()), vector['message_hex']);
        expect(decoded.protocolVersion, 2);
      });
    }

    for (final vector in entries('remote_messages')) {
      test('${vector['name']} round-trips through RemoteMessage', () {
        final bytes = hexToBytes(vector['message_hex'] as String);
        final decoded = RemoteMessage.fromBuffer(bytes);
        expect(bytesToHex(decoded.writeToBuffer()), vector['message_hex']);
      });
    }
  });

  group('encode side matches reference vectors', () {
    test('pairing request built in Dart serializes identically', () {
      final msg = OuterMessage(
        protocolVersion: 2,
        status: OuterMessage_Status.STATUS_OK,
        pairingRequest: PairingRequest(
          serviceName: 'atvremote',
          clientName: 'remote-tv',
        ),
      );
      final expected = entries(
        'pairing_messages',
      ).firstWhere((v) => v['name'] == 'outer_pairing_request');
      expect(bytesToHex(msg.writeToBuffer()), expected['message_hex']);
      expect(
        bytesToHex(AndroidTvMessageCodec().encodeFrame(msg.writeToBuffer())),
        expected['frame_hex'],
      );
    });

    test('options built in Dart serializes identically', () {
      final msg = OuterMessage(
        protocolVersion: 2,
        status: OuterMessage_Status.STATUS_OK,
      );
      msg.ensureOptions()
        ..preferredRole = Options_RoleType.ROLE_TYPE_INPUT
        ..inputEncodings.add(
          Options_Encoding(
            type: Options_Encoding_EncodingType.ENCODING_TYPE_HEXADECIMAL,
            symbolLength: 6,
          ),
        );
      final expected = entries(
        'pairing_messages',
      ).firstWhere((v) => v['name'] == 'outer_options');
      expect(bytesToHex(msg.writeToBuffer()), expected['message_hex']);
    });

    test('key inject built in Dart serializes identically', () {
      final msg = RemoteMessage();
      msg.ensureRemoteKeyInject()
        ..keyCode = RemoteKeyCode.KEYCODE_POWER
        ..direction = RemoteDirection.SHORT;
      final expected = entries(
        'remote_messages',
      ).firstWhere((v) => v['name'] == 'remote_key_inject_power');
      expect(bytesToHex(msg.writeToBuffer()), expected['message_hex']);
      expect(
        bytesToHex(AndroidTvMessageCodec().encodeFrame(msg.writeToBuffer())),
        expected['frame_hex'],
      );
    });

    test('ping response echoes the reference request value', () {
      final request = RemoteMessage.fromBuffer(
        hexToBytes(
          entries('remote_messages').firstWhere(
                (v) => v['name'] == 'remote_ping_request',
              )['message_hex']
              as String,
        ),
      );
      final reply = RemoteMessage()
        ..ensureRemotePingResponse().val1 = request.remotePingRequest.val1;
      final expected = entries(
        'remote_messages',
      ).firstWhere((v) => v['name'] == 'remote_ping_response');
      expect(bytesToHex(reply.writeToBuffer()), expected['message_hex']);
    });
  });
}
