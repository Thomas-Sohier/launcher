import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/domain/rumble_intensity.dart';
import 'package:switch_launcher/src/features/rumble/application/linux_evdev_rumble.dart';
import 'package:switch_launcher/src/features/rumble/application/rumble_port.dart';

class _FakeRumblePort implements RumblePort {
  _FakeRumblePort({this.available = true, this.readValue, this.setError});

  final bool available;
  final RumbleIntensity? readValue;
  final Exception? setError;
  final List<RumbleIntensity> calls = [];
  bool disposed = false;

  @override
  bool isAvailable() => available;

  @override
  Future<RumbleIntensity?> read() async => readValue;

  @override
  Future<void> setIntensity(RumbleIntensity intensity) async {
    calls.add(intensity);
    final error = setError;
    if (error != null) throw error;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

class _ThrowingExternalRumble extends LinuxEvdevRumble {
  _ThrowingExternalRumble(this.error);

  final Error error;
  final List<RumbleIntensity> calls = [];

  @override
  Future<int> setGain(RumbleIntensity intensity) async {
    calls.add(intensity);
    throw error;
  }
}

void main() {
  group('rumbleIntensityToFfGain', () {
    test('maps all intensities to expected FF_GAIN values', () {
      expect(rumbleIntensityToFfGain(RumbleIntensity.off), 0);
      expect(rumbleIntensityToFfGain(RumbleIntensity.low), 0x4000);
      expect(rumbleIntensityToFfGain(RumbleIntensity.medium), 0x8000);
      expect(rumbleIntensityToFfGain(RumbleIntensity.high), 0xFFFF);
    });
  });

  group('encodeFfGainEvent', () {
    test('encodes 24-byte 64-bit little-endian struct input_event', () {
      for (final intensity in RumbleIntensity.values) {
        final bytes = encodeFfGainEvent(intensity);
        expect(bytes.length, 24);
        expect(bytes.sublist(0, 16), everyElement(0));

        final view = ByteData.sublistView(bytes);
        expect(view.getUint16(16, Endian.little), evFf);
        expect(view.getUint16(18, Endian.little), ffGain);
        expect(
          view.getInt32(20, Endian.little),
          rumbleIntensityToFfGain(intensity),
        );
      }
    });
  });

  group('hasFfGainCapability', () {
    test('detects FF_GAIN bit (0x60) in multi-word MSB-first bitmasks', () {
      expect(hasFfGainCapability('100000000 0'), isTrue);
      expect(hasFfGainCapability('100070000 1000000000000000'), isTrue);
      expect(hasFfGainCapability('  0 100000000 0000000000000000 \n'), isTrue);
      expect(hasFfGainCapability('8000000100000000 0'), isTrue);
    });

    test('returns false when bit is not set or input is single-word', () {
      expect(hasFfGainCapability('0'), isFalse);
      expect(hasFfGainCapability('100000000'), isFalse);
      expect(hasFfGainCapability('0 100000000'), isFalse);
      expect(hasFfGainCapability('200000000 0'), isFalse);
    });

    test('returns false for empty or malformed strings', () {
      expect(hasFfGainCapability(''), isFalse);
      expect(hasFfGainCapability('   '), isFalse);
      expect(hasFfGainCapability('not-hex'), isFalse);
      expect(hasFfGainCapability('zzzz 100000000 0'), isFalse);
      expect(hasFfGainCapability('-100000000 0'), isFalse);
    });
  });

  group('LinuxEvdevRumble', () {
    test(
      'writes only to FF_GAIN-capable event nodes and ignores per-device errors',
      () async {
        final caps = <String, String?>{
          p.join('/sys/class/input', 'event0', 'device', 'capabilities', 'ff'):
              '100000000 0',
          p.join('/sys/class/input', 'event1', 'device', 'capabilities', 'ff'):
              '0',
          p.join('/sys/class/input', 'event2', 'device', 'capabilities', 'ff'):
              '100000000 0',
          p.join('/sys/class/input', 'event3', 'device', 'capabilities', 'ff'):
              null,
          p.join('/sys/class/input', 'event4', 'device', 'capabilities', 'ff'):
              '100000000 0',
        };
        final written = <String, Uint8List>{};
        final evdev = LinuxEvdevRumble(
          listEventNodes: (_) async => [
            'mice',
            'event0',
            'event1',
            'event2',
            'event3',
            'event4',
          ],
          readCapability: (path) async => caps[path],
          writeEvent: (path, bytes) async {
            if (path == p.join('/dev/input', 'event2')) {
              throw FileSystemException('Permission denied', path);
            }
            written[path] = bytes;
          },
        );

        final updated = await evdev.setGain(RumbleIntensity.medium);

        expect(updated, 2);
        expect(written.keys, [
          p.join('/dev/input', 'event0'),
          p.join('/dev/input', 'event4'),
        ]);
        for (final payload in written.values) {
          expect(payload, encodeFfGainEvent(RumbleIntensity.medium));
        }
      },
    );
  });

  group('CompositeRumble', () {
    test('delegates isAvailable, read, and dispose to primary', () async {
      final primary = _FakeRumblePort(readValue: RumbleIntensity.low);
      final composite = CompositeRumble(
        primary: primary,
        external: LinuxEvdevRumble(listEventNodes: (_) async => const []),
      );

      expect(composite.isAvailable(), isTrue);
      expect(await composite.read(), RumbleIntensity.low);
      await composite.dispose();
      expect(primary.disposed, isTrue);
    });

    test('calls both primary and external on setIntensity', () async {
      final primary = _FakeRumblePort();
      final written = <String>[];
      final external = LinuxEvdevRumble(
        listEventNodes: (_) async => ['event5'],
        readCapability: (_) async => '100000000 0',
        writeEvent: (path, _) async => written.add(path),
      );
      final composite = CompositeRumble(primary: primary, external: external);

      await composite.setIntensity(RumbleIntensity.high);

      expect(primary.calls, [RumbleIntensity.high]);
      expect(written, [p.join('/dev/input', 'event5')]);
    });

    test('skips unavailable primary and still updates external', () async {
      final primary = _FakeRumblePort(available: false);
      final written = <String>[];
      final external = LinuxEvdevRumble(
        listEventNodes: (_) async => ['event6'],
        readCapability: (_) async => '100000000 0',
        writeEvent: (path, _) async => written.add(path),
      );
      final composite = CompositeRumble(primary: primary, external: external);

      await composite.setIntensity(RumbleIntensity.low);

      expect(primary.calls, isEmpty);
      expect(written, [p.join('/dev/input', 'event6')]);
    });

    test('propagates primary errors', () async {
      final primary = _FakeRumblePort(setError: const RumbleException('boom'));
      final external = LinuxEvdevRumble(listEventNodes: (_) async => const []);
      final composite = CompositeRumble(primary: primary, external: external);

      await expectLater(
        composite.setIntensity(RumbleIntensity.medium),
        throwsA(isA<RumbleException>()),
      );
    });

    test('swallows unexpected external errors', () async {
      final primary = _FakeRumblePort();
      final external = _ThrowingExternalRumble(StateError('unexpected'));
      final composite = CompositeRumble(primary: primary, external: external);

      await composite.setIntensity(RumbleIntensity.off);

      expect(primary.calls, [RumbleIntensity.off]);
      expect(external.calls, [RumbleIntensity.off]);
    });
  });
}
