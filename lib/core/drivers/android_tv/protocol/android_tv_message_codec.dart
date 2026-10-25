import 'dart:typed_data';

import 'package:injectable/injectable.dart';

/// Frame codec for Android TV Remote v2.
///
/// Wire format (see `androidtvremote2/base.py`):
///   varint(message length) followed by the serialized protobuf bytes.
/// No type field, no fixed-width header. The protobuf schema itself tells you
/// which message it is (`polo.OuterMessage` on 6467, `remote.RemoteMessage` on
/// 6466).
///
/// [addChunk] is a streaming decoder: a TCP read may deliver a partial varint, a
/// partial message, several messages, or any split in between.
@Singleton()
class AndroidTvMessageCodec {
  /// Hard cap on a single frame (1 MB). A larger length prefix means the stream
  /// is corrupt and cannot be resynchronized.
  static const int maxMessageSize = 1 << 20;

  Uint8List _buffer = Uint8List(1024);
  int _length = 0;

  /// Prefix [message] with its varint length.
  Uint8List encodeFrame(List<int> message) {
    final header = <int>[];
    var remaining = message.length;
    while (remaining >= 0x80) {
      header.add((remaining & 0x7f) | 0x80);
      remaining >>= 7;
    }
    header.add(remaining);

    final frame = Uint8List(header.length + message.length);
    frame.setRange(0, header.length, header);
    frame.setRange(header.length, frame.length, message);
    return frame;
  }

  /// Feed raw bytes from the transport and get back every frame that is now
  /// complete. Incomplete trailing bytes stay buffered for the next call.
  ///
  /// Throws [FormatException] on a length prefix that cannot be valid; the
  /// buffer is cleared because the stream cannot be resynchronized.
  List<Uint8List> addChunk(List<int> chunk) {
    _append(chunk);
    final messages = <Uint8List>[];
    var offset = 0;
    while (true) {
      final header = _readVarint(offset);
      if (header == null) break; // varint not fully received yet
      final (length, bodyStart) = header;
      if (length > maxMessageSize) {
        _clear();
        throw FormatException(
          'Frame length $length exceeds max $maxMessageSize bytes',
        );
      }
      final end = bodyStart + length;
      if (end > _length) break; // body not fully received yet
      messages.add(Uint8List.fromList(_buffer.sublist(bodyStart, end)));
      offset = end;
    }
    if (offset > 0) {
      _buffer.setRange(0, _length - offset, _buffer, offset);
      _length -= offset;
    }
    return messages;
  }

  /// Drop any buffered bytes (new connection or corrupt stream).
  void reset() => _clear();

  /// Decode a little-endian base-128 varint at [start].
  /// Returns `(value, indexAfterVarint)`, or null when the varint is truncated.
  (int, int)? _readVarint(int start) {
    var value = 0;
    var shift = 0;
    for (var i = start; i < _length; i++) {
      final byte = _buffer[i];
      value |= (byte & 0x7f) << shift;
      if (byte & 0x80 == 0) return (value, i + 1);
      shift += 7;
      if (shift >= 64) {
        _clear();
        throw const FormatException('Varint length prefix exceeds 64 bits');
      }
    }
    return null;
  }

  void _append(List<int> chunk) {
    if (chunk.isEmpty) return;
    final required = _length + chunk.length;
    if (required > _buffer.length) {
      var size = _buffer.length;
      while (size < required) {
        size *= 2;
      }
      _buffer = Uint8List(size)..setRange(0, _length, _buffer);
    }
    _buffer.setRange(_length, required, chunk);
    _length = required;
  }

  void _clear() {
    _length = 0;
    _buffer = Uint8List(1024);
  }
}
