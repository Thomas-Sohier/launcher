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
        'event': DaemonEvents.snapshot,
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
        'event': DaemonEvents.guidePressed,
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
        'event': DaemonEvents.activity,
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

  group('Protocol DTO value equality and JSON', () {
    test('DaemonCommand deep equality and immutability', () {
      final a = DaemonCommand(
        DaemonCommands.launch,
        params: const <String, Object?>{
          'id': 'game:1',
          'args': <Object?>['-f', '--fullscreen'],
        },
      );
      final b = DaemonCommand(
        DaemonCommands.launch,
        params: const <String, Object?>{
          'id': 'game:1',
          'args': <Object?>['-f', '--fullscreen'],
        },
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(() => a.params['extra'] = true, throwsUnsupportedError);
    });

    test('DaemonResponse round-trips ok and error envelopes', () {
      final ok = DaemonResponse.ok(
        id: 7,
        result: const <String, Object?>{'accepted': true},
      );
      expect(DaemonResponse.fromJson(ok.toJson()), equals(ok));

      const err = DaemonResponse.error(
        id: 8,
        error: DaemonErrorDto(
          code: DaemonErrorCodes.invalidState,
          message: 'cannot close',
        ),
      );
      expect(DaemonResponse.fromJson(err.toJson()), equals(err));
      expect(err.ok, isFalse);
    });

    test('DaemonSnapshotDto and DaemonOsdRequest round-trip cleanly', () {
      const snapshot = DaemonSnapshotDto(
        state: 'paused',
        applicationId: 'steam:480430',
        title: 'Prey',
        guideState: 'open',
        inputIsolationState: 'acquired',
        inputIsolationGeneration: 4,
        applicationInFront: true,
      );
      expect(DaemonSnapshotDto.fromJson(snapshot.toJson()), equals(snapshot));

      const osd = DaemonOsdRequest(
        kind: DaemonOsdKind.volume,
        level: 45,
        durationMs: 1500,
      );
      expect(DaemonOsdRequest.fromJson(osd.toJson()), equals(osd));
    });
  });
}
