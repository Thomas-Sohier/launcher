import 'dart:convert';
import 'dart:typed_data';

import 'package:launcher_daemon_client/launcher_daemon_client.dart';
import 'package:test/test.dart';

void main() {
  group('FrameEncoder / FrameDecoder', () {
    const encoder = FrameEncoder();

    test('round-trips a single JSON message with big-endian uint32 header', () {
      final message = <String, Object?>{
        'id': 1,
        'cmd': DaemonCommands.hello,
        'params': <String, Object?>{'protocolVersion': kDaemonProtocolVersion},
      };
      final frame = encoder.encodeJson(message);
      final expectedLength = ByteData.sublistView(frame).getUint32(0);
      expect(expectedLength, equals(frame.length - kDaemonFrameHeaderBytes));

      final decoder = FrameDecoder();
      final decoded = decoder.add(frame);
      expect(decoded, equals([message]));
      expect(decoder.bufferedBytes, equals(0));
    });

    test('handles byte-by-byte fragmentation across header and payload', () {
      final message = <String, Object?>{
        'event': 'snapshot',
        'data': <String, Object?>{'title': 'Prey — 2017'},
      };
      final frame = encoder.encodeJson(message);
      final decoder = FrameDecoder();

      final results = <Map<String, Object?>>[];
      for (var i = 0; i < frame.length; i++) {
        results.addAll(decoder.add(<int>[frame[i]]));
      }

      expect(results, equals([message]));
      expect(decoder.bufferedBytes, equals(0));
    });

    test('decodes multiple coalesced frames in a single chunk', () {
      final msg1 = <String, Object?>{
        'id': 1,
        'ok': true,
        'result': <String, Object?>{},
      };
      final msg2 = <String, Object?>{
        'event': 'guidePressed',
        'data': <String, Object?>{},
      };
      final msg3 = <String, Object?>{
        'id': 2,
        'ok': false,
        'error': <String, Object?>{'code': 'busy', 'message': 'already active'},
      };

      final combined = Uint8List.fromList(<int>[
        ...encoder.encodeJson(msg1),
        ...encoder.encodeJson(msg2),
        ...encoder.encodeJson(msg3),
      ]);

      final decoder = FrameDecoder();
      expect(decoder.add(combined), equals([msg1, msg2, msg3]));
      expect(decoder.bufferedBytes, equals(0));
    });

    test('handles split UTF-8 multi-byte characters cleanly', () {
      final message = <String, Object?>{
        'event': 'activity',
        'data': <String, Object?>{'kind': 'éèàç🎮'},
      };
      final frame = encoder.encodeJson(message);
      final decoder = FrameDecoder();

      expect(decoder.add(frame.sublist(0, 7)), isEmpty);
      expect(decoder.add(frame.sublist(7, 15)), isEmpty);
      expect(decoder.add(frame.sublist(15)), equals([message]));
    });

    test('rejects empty payload on encode', () {
      expect(
        () => encoder.encodeBytes(Uint8List(0)),
        throwsA(isA<DaemonFramingException>()),
      );
    });

    test('rejects payload exceeding maxPayloadBytes on encode and decode', () {
      const smallEncoder = FrameEncoder(maxPayloadBytes: 16);
      expect(
        () => smallEncoder.encodeBytes(Uint8List(17)),
        throwsA(isA<DaemonFramingException>()),
      );

      final header = Uint8List(4);
      ByteData.sublistView(header).setUint32(0, kDaemonMaxPayloadBytes + 1);
      final decoder = FrameDecoder();
      expect(() => decoder.add(header), throwsA(isA<DaemonFramingException>()));
      expect(decoder.bufferedBytes, equals(0));
    });

    test('rejects zero-length frame on decode', () {
      final decoder = FrameDecoder();
      expect(
        () => decoder.add(Uint8List(4)),
        throwsA(isA<DaemonFramingException>()),
      );
      expect(decoder.bufferedBytes, equals(0));
    });

    test('rejects invalid UTF-8, invalid JSON, and non-object JSON roots', () {
      final decoder = FrameDecoder();

      final badUtf8 = encoder.encodeBytes(
        Uint8List.fromList(<int>[0xff, 0xfe]),
      );
      expect(
        () => decoder.add(badUtf8),
        throwsA(isA<DaemonFramingException>()),
      );

      final badJson = encoder.encodeBytes(utf8.encode('{not-json'));
      expect(
        () => decoder.add(badJson),
        throwsA(isA<DaemonFramingException>()),
      );

      final arrayJson = encoder.encodeBytes(utf8.encode('[1, 2, 3]'));
      expect(
        () => decoder.add(arrayJson),
        throwsA(isA<DaemonFramingException>()),
      );
    });

    test('reset clears buffered partial bytes', () {
      final frame = encoder.encodeJson(<String, Object?>{'id': 1, 'ok': true});
      final decoder = FrameDecoder();
      expect(decoder.add(frame.sublist(0, 5)), isEmpty);
      expect(decoder.bufferedBytes, equals(5));
      decoder.reset();
      expect(decoder.bufferedBytes, equals(0));
      expect(
        decoder.add(frame),
        equals([
          <String, Object?>{'id': 1, 'ok': true},
        ]),
      );
    });
  });

  group('Protocol DTOs', () {
    test('DaemonCommand params are immutable', () {
      final command = DaemonCommand.hello();
      expect(() => command.params['extra'] = true, throwsUnsupportedError);
    });

    test('DaemonResponse parses ok and error envelopes', () {
      final ok = DaemonResponse.fromJson(const <String, Object?>{
        'id': 7,
        'ok': true,
        'result': <String, Object?>{'shown': true},
      });
      expect(ok.ok, isTrue);
      expect(ok.result, <String, Object?>{'shown': true});

      final error = DaemonResponse.fromJson(const <String, Object?>{
        'id': 8,
        'ok': false,
        'error': <String, Object?>{'code': 'invalid_request', 'message': 'no'},
      });
      expect(error.ok, isFalse);
      expect(error.error!.code, 'invalid_request');
    });

    test('DaemonOsdRequest omits absent fields', () {
      const osd = DaemonOsdRequest(kind: DaemonOsdKind.volume, level: 45);
      expect(osd.toJson(), <String, Object?>{'kind': 'volume', 'level': 45});
    });
  });
}
