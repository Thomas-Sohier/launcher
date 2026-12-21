// Wire format (i3 IPC): the 6-byte magic "i3-ipc", a uint32 payload length and
// a uint32 message type (both host-endian → little-endian on x86-64/aarch64),
// then a JSON payload. Event replies have the high bit (0x80000000) set on the
// type.

import 'dart:convert';
import 'dart:typed_data';

/// Types de messages et requêtes IPC Sway/i3.
class SwayMsgType {
  static const int runCommand = 0;
  static const int getWorkspaces = 1;
  static const int subscribe = 2;
  static const int getOutputs = 3;
  static const int getTree = 4;

  const SwayMsgType._();
}

const int _eventBit = 0x80000000;

/// Type d'événement « fenêtre » (voir [SwayFrame.eventType]).
const int swayWindowEventType = 3;

final Uint8List _magic = Uint8List.fromList(utf8.encode('i3-ipc'));

/// Trame IPC i3/Sway décodée.
class SwayFrame {
  const SwayFrame(this.type, this.payload);
  final int type;
  final String payload;
  bool get isEvent => (type & _eventBit) != 0;
  int get eventType => type & ~_eventBit;
}

/// Parseur incrémental haute performance pour le flux binaire i3-ipc.
class SwayFrameParser {
  final BytesBuilder _buffer = BytesBuilder(copy: false);

  Iterable<SwayFrame> add(List<int> chunk) sync* {
    _buffer.add(chunk);
    final data = _buffer.toBytes();
    var offset = 0;

    while (data.length - offset >= 14) {
      // Validation du magic "i3-ipc" (6 octets)
      var magicValid = true;
      for (var i = 0; i < 6; i++) {
        if (data[offset + i] != _magic[i]) {
          magicValid = false;
          break;
        }
      }

      if (!magicValid) {
        _buffer.clear();
        throw const FormatException('Sway IPC: bad stream magic sequence');
      }

      final view = ByteData.sublistView(data, offset);
      final length = view.getUint32(6, Endian.little);
      final type = view.getUint32(10, Endian.little);
      final frameTotal = 14 + length;

      // Attendre les octets restants si la trame est incomplète
      if (data.length - offset < frameTotal) break;

      final payloadBytes = Uint8List.sublistView(
        data,
        offset + 14,
        offset + frameTotal,
      );
      final payload = utf8.decode(payloadBytes);

      yield SwayFrame(type, payload);
      offset += frameTotal;
    }

    _buffer.clear();
    if (offset < data.length) {
      _buffer.add(Uint8List.sublistView(data, offset));
    }
  }
}

Uint8List encodeSwayFrame(int type, String payload) {
  final body = utf8.encode(payload);
  final out = BytesBuilder(copy: false);
  out.add(_magic);

  final header = ByteData(8)
    ..setUint32(0, body.length, Endian.little)
    ..setUint32(4, type, Endian.little);

  out.add(header.buffer.asUint8List());
  out.add(body);
  return out.toBytes();
}
