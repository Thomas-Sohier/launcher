import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/domain/rumble_intensity.dart';
import 'package:switch_launcher/src/features/rumble/application/linux_rumble.dart';
import 'package:switch_launcher/src/features/rumble/application/rumble_port.dart';

void main() {
  group('LinuxRumble', () {
    const sysfsPath =
        '/sys/class/leds/go:rgb:joystick_rings/device/rumble_intensity';

    test('reports unavailable when sysfs attribute is missing', () async {
      final rumble = LinuxRumble(
        exists: (_) => false,
        readFile: (_) async => 'high\n',
        writeFile: (_, _) async {},
      );
      expect(rumble.isAvailable(), isFalse);
      expect(await rumble.read(), isNull);
    });

    test('reads valid intensity and returns null for unknown value', () async {
      var value = 'medium\n';
      final rumble = LinuxRumble(
        exists: (_) => true,
        readFile: (_) async => value,
        writeFile: (_, _) async {},
      );
      expect(rumble.isAvailable(), isTrue);
      expect(await rumble.read(), RumbleIntensity.medium);

      value = 'turbo\n';
      expect(await rumble.read(), isNull);
    });

    test(
      'setIntensity writes expected sysfs values and skips no-op writes',
      () async {
        var current = 'high';
        final writes = <String>[];
        final rumble = LinuxRumble(
          exists: (_) => true,
          readFile: (_) async => '$current\n',
          writeFile: (_, value) async {
            writes.add(value);
            current = value;
          },
        );
        await rumble.setIntensity(RumbleIntensity.high);
        expect(writes, isEmpty);

        for (final intensity in [
          RumbleIntensity.off,
          RumbleIntensity.low,
          RumbleIntensity.medium,
          RumbleIntensity.high,
        ]) {
          await rumble.setIntensity(intensity);
          expect(writes.last, intensity.name);
        }
        expect(writes, ['off', 'low', 'medium', 'high']);
      },
    );

    test('wraps FileSystemException in RumbleException', () async {
      final rumble = LinuxRumble(
        exists: (_) => true,
        readFile: (_) async =>
            throw const FileSystemException('Permission denied', sysfsPath),
        writeFile: (_, _) async =>
            throw const FileSystemException('Permission denied', sysfsPath),
      );
      await expectLater(rumble.read(), throwsA(isA<RumbleException>()));
      await expectLater(
        rumble.setIntensity(RumbleIntensity.low),
        throwsA(isA<RumbleException>()),
      );
    });

    test('discovers rumble_intensity under /sys/bus/hid/devices', () async {
      const discovered =
          '/sys/bus/hid/devices/0003:17EF:61EB.0001/rumble_intensity';
      final writes = <String, String>{};
      final rumble = LinuxRumble(
        listHidDirs: (_) => const [
          '/sys/bus/hid/devices/0003:046D:C52B.0001',
          '/sys/bus/hid/devices/0003:17EF:61EB.0001',
        ],
        exists: (path) => path == discovered,
        readFile: (_) async => 'low\n',
        writeFile: (path, value) async => writes[path] = value,
      );
      expect(rumble.isAvailable(), isTrue);
      expect(await rumble.read(), RumbleIntensity.low);
      await rumble.setIntensity(RumbleIntensity.high);
      expect(writes, {discovered: 'high'});
    });
  });

  group('UnsupportedRumble', () {
    test('is inert', () async {
      const rumble = UnsupportedRumble();
      expect(rumble.isAvailable(), isFalse);
      expect(await rumble.read(), isNull);
      await rumble.setIntensity(RumbleIntensity.off);
      await rumble.dispose();
    });
  });
}
