import 'dart:convert';
import 'dart:typed_data';

/// Size of the binary length prefix preceding every IPC JSON frame.
const int kDaemonFrameHeaderBytes = 4;

/// Maximum permitted UTF-8 JSON payload length, same as the daemon's
/// `kMaxFrameSize`.
const int kDaemonMaxPayloadBytes = 64 * 1024;

/// Raised when an incoming or outgoing IPC frame violates framing or JSON rules.
class DaemonFramingException implements Exception {
  const DaemonFramingException(this.message);

  final String message;

  @override
  String toString() => 'DaemonFramingException($message)';
}

/// Encodes JSON objects into length-prefixed binary frames (`uint32` BE + UTF-8).
class FrameEncoder {
  const FrameEncoder({this.maxPayloadBytes = kDaemonMaxPayloadBytes});

  final int maxPayloadBytes;

  /// Wraps a raw UTF-8 payload in a big-endian 4-byte length prefix.
  Uint8List encodeBytes(Uint8List payload) {
    final length = payload.length;
    if (length == 0) {
      throw const DaemonFramingException('Payload must not be empty');
    }
    if (length > maxPayloadBytes) {
      throw DaemonFramingException(
        'Payload size $length exceeds maximum $maxPayloadBytes bytes',
      );
    }
    final frame = Uint8List(kDaemonFrameHeaderBytes + length);
    ByteData.sublistView(frame).setUint32(0, length);
    frame.setRange(kDaemonFrameHeaderBytes, frame.length, payload);
    return frame;
  }

  /// Encodes a JSON object as UTF-8 and frames it with a big-endian length.
  Uint8List encodeJson(Map<String, Object?> message) {
    final String encoded;
    try {
      encoded = jsonEncode(message);
    } on Object catch (error) {
      throw DaemonFramingException('Failed to encode JSON payload: $error');
    }
    return encodeBytes(utf8.encode(encoded));
  }
}

/// Stateful decoder for length-prefixed binary frames over a byte stream.
///
/// Handles arbitrary fragmentation and multiple coalesced frames in a single
/// chunk. Invalid lengths, malformed UTF-8, invalid JSON, or non-object JSON
/// roots raise [DaemonFramingException] and reset the internal buffer.
class FrameDecoder {
  FrameDecoder({this.maxPayloadBytes = kDaemonMaxPayloadBytes});

  final int maxPayloadBytes;

  Uint8List _buffer = Uint8List(0);
  int _readOffset = 0;

  /// Number of unread bytes currently buffered.
  int get bufferedBytes => _buffer.length - _readOffset;

  /// Clears any partially buffered bytes.
  void reset() {
    _buffer = Uint8List(0);
    _readOffset = 0;
  }

  /// Appends [chunk] and returns all complete raw frame payloads decoded so far.
  List<Uint8List> addRaw(List<int> chunk) {
    if (chunk.isEmpty) return const <Uint8List>[];

    _append(chunk);
    final payloads = <Uint8List>[];

    while (bufferedBytes >= kDaemonFrameHeaderBytes) {
      final header = ByteData.sublistView(
        _buffer,
        _readOffset,
        _readOffset + kDaemonFrameHeaderBytes,
      );
      final length = header.getUint32(0);
      if (length == 0) {
        reset();
        throw const DaemonFramingException('Frame length must be positive');
      }
      if (length > maxPayloadBytes) {
        reset();
        throw DaemonFramingException(
          'Frame length $length exceeds maximum $maxPayloadBytes bytes',
        );
      }

      final frameSize = kDaemonFrameHeaderBytes + length;
      if (bufferedBytes < frameSize) {
        break;
      }

      final payloadStart = _readOffset + kDaemonFrameHeaderBytes;
      final payloadEnd = payloadStart + length;
      payloads.add(
        Uint8List.fromList(_buffer.sublist(payloadStart, payloadEnd)),
      );
      _readOffset = payloadEnd;
    }

    _compact();
    return payloads;
  }

  /// Appends [chunk] and returns all complete decoded JSON objects.
  List<Map<String, Object?>> add(List<int> chunk) {
    final rawPayloads = addRaw(chunk);
    if (rawPayloads.isEmpty) return const <Map<String, Object?>>[];

    final messages = <Map<String, Object?>>[];
    for (final payload in rawPayloads) {
      final String text;
      try {
        text = utf8.decode(payload);
      } on FormatException catch (error) {
        reset();
        throw DaemonFramingException('Invalid UTF-8 payload: ${error.message}');
      }

      final Object? decoded;
      try {
        decoded = jsonDecode(text);
      } on FormatException catch (error) {
        reset();
        throw DaemonFramingException('Invalid JSON payload: ${error.message}');
      }

      if (decoded is! Map<Object?, Object?>) {
        reset();
        throw const DaemonFramingException('JSON frame root must be an object');
      }

      final normalized = <String, Object?>{};
      for (final entry in decoded.entries) {
        final key = entry.key;
        if (key is! String) {
          reset();
          throw const DaemonFramingException(
            'JSON object keys must be strings',
          );
        }
        normalized[key] = entry.value;
      }
      messages.add(normalized);
    }
    return messages;
  }

  void _append(List<int> chunk) {
    final unread = bufferedBytes;
    if (unread == 0) {
      _buffer = Uint8List.fromList(chunk);
      _readOffset = 0;
      return;
    }
    final combined = Uint8List(unread + chunk.length);
    combined.setRange(0, unread, _buffer, _readOffset);
    combined.setRange(unread, combined.length, chunk);
    _buffer = combined;
    _readOffset = 0;
  }

  void _compact() {
    if (_readOffset == 0) return;
    final unread = bufferedBytes;
    if (unread == 0) {
      _buffer = Uint8List(0);
      _readOffset = 0;
      return;
    }
    if (_readOffset >= 4096 && _readOffset >= _buffer.length ~/ 2) {
      _buffer = Uint8List.fromList(_buffer.sublist(_readOffset));
      _readOffset = 0;
    }
  }
}
