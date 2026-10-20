import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/audio/application/sound_output_port.dart';
import 'package:switch_launcher/src/features/audio/application/sound_player.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';

void main() {
  group('SoundEffects', () {
    test('is a silent no-op when the output cannot be opened', () async {
      final sfx = SoundEffects();
      await Future.wait([sfx.start(device: 'missing'), sfx.start()]);
      expect(sfx.isAvailable, isFalse);
      sfx
        ..play(SoundEffect.move)
        ..stopAll()
        ..volume = 2;
      expect(sfx.volume, 1);
      await sfx.dispose();
      await sfx.dispose();
    });

    test('ignores calls before start and after dispose', () async {
      final sfx = SoundEffects();
      sfx.play(SoundEffect.select);
      expect(sfx.volume, .7);
      expect(sfx.enabled, isTrue);
      await sfx.dispose();
      await sfx.start(device: 'missing');
      sfx.play(SoundEffect.select);
      expect(sfx.isAvailable, isFalse);
    });

    test('streams a played effect to the injected output', () async {
      final reports = ReceivePort();
      addTearDown(reports.close);
      final events = StreamIterator(reports);
      final sfx = SoundEffects(output: _ReportingOutput(reports.sendPort));

      await sfx.start(device: 'speaker');
      expect(sfx.isAvailable, isTrue);
      expect(await _next(events), 'open speaker');

      sfx.play(SoundEffect.select);
      expect(await _next(events), 'write');

      await sfx.dispose();
      expect(sfx.isAvailable, isFalse);
      var last = '';
      while (last != 'close') {
        last = await _next(events);
      }
    });
  });
}

Future<String> _next(StreamIterator<dynamic> events) async {
  final moved = await events.moveNext().timeout(const Duration(seconds: 5));
  expect(moved, isTrue);
  return events.current as String;
}

/// Sent to the worker isolate: reports through [_reports] instead of playing.
/// A write is reported once per stream, the chunks being paced by a timer.
class _ReportingOutput implements SoundOutputPort {
  const _ReportingOutput(this._reports);

  final SendPort _reports;

  @override
  SoundOutput open({
    required String device,
    required int sampleRate,
    required Duration latency,
  }) {
    _reports.send('open $device');
    return _ReportingStream(_reports);
  }
}

class _ReportingStream implements SoundOutput {
  _ReportingStream(this._reports);

  final SendPort _reports;
  bool _writing = false;

  @override
  void write(Int16List samples) {
    if (!_writing) _reports.send('write');
    _writing = true;
  }

  @override
  void drop() => _writing = false;

  @override
  void close() => _reports.send('close');
}
