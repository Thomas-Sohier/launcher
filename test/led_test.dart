import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/domain/led_mode.dart';
import 'package:switch_launcher/src/features/battery/models/battery_eco_state.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/led/application/led_port.dart';
import 'package:switch_launcher/src/features/led/application/linux_led.dart';
import 'package:switch_launcher/src/providers/led_providers.dart';

void main() {
  group('LinuxLed', () {
    const base = '/sys/class/leds/go:rgb:joystick_rings';

    test('reports unsupported when sysfs attributes are missing', () {
      final led = LinuxLed(
        exists: (_) => false,
        readFile: (_) async => '',
        writeFile: (_, _) async {},
      );
      expect(led.isSupported, isFalse);
    });

    test('setOff writes false to enabled', () async {
      final writes = <String, String>{};
      final led = LinuxLed(
        exists: (_) => true,
        readFile: (_) async => '100',
        writeFile: (path, value) async => writes[path] = value,
      );
      expect(led.isSupported, isTrue);
      await led.setOff();
      expect(writes['$base/enabled'], 'false');
    });

    test('setColor scales RGB and brightness and enables LEDs', () async {
      final log = <(String, String)>[];
      final writes = <String, String>{};
      final files = <String, String>{
        '$base/multi_max_intensity': '100 100 100\n',
        '$base/max_brightness': '100\n',
      };
      final led = LinuxLed(
        exists: (_) => true,
        readFile: (path) async => files[path] ?? '',
        writeFile: (path, value) async {
          log.add((path, value));
          writes[path] = value;
        },
      );
      await led.setColor(
        const LedColor(red: 0, green: 229, blue: 255),
        brightnessPercent: 25,
      );
      expect(log.take(3).toList(), [
        ('$base/profile', '1'),
        ('$base/mode', 'dynamic'),
        ('$base/mode', 'custom'),
      ]);
      expect(writes['$base/mode'], 'custom');
      expect(writes['$base/effect'], 'monocolor');
      expect(writes['$base/multi_intensity'], '0 90 100');
      expect(writes['$base/brightness'], '25');
      expect(writes['$base/enabled'], 'true');

      // Subsequent updates skip profile/dynamic resync while healthy.
      log.clear();
      await led.setColor(LedColor.white);
      expect(log.where((e) => e.$1 == '$base/profile'), isEmpty);
      expect(log.where((e) => e.$2 == 'dynamic'), isEmpty);
    });

    test('resyncs profile/mode again after a transient disconnect', () async {
      final log = <(String, String)>[];
      var fail = false;
      final led = LinuxLed(
        exists: (_) => true,
        readFile: (_) async => '100',
        writeFile: (path, value) async {
          if (fail) {
            throw FileSystemException(
              'writeFrom failed',
              path,
              const OSError('gone', 19),
            );
          }
          log.add((path, value));
        },
      );
      await led.setColor(LedColor.white);
      fail = true;
      await expectLater(
        led.setColor(LedColor.white),
        throwsA(isA<LedException>()),
      );
      fail = false;
      log.clear();
      await led.setColor(LedColor.white);
      expect(log.take(3).toList(), [
        ('$base/profile', '1'),
        ('$base/mode', 'dynamic'),
        ('$base/mode', 'custom'),
      ]);
    });

    test('wraps write failures in LedException', () async {
      final led = LinuxLed(
        exists: (_) => true,
        readFile: (_) async => '100',
        writeFile: (_, _) async => throw StateError('permission denied'),
      );
      await expectLater(led.setOff(), throwsA(isA<LedException>()));
      await expectLater(
        led.setColor(LedColor.white),
        throwsA(isA<LedException>()),
      );
    });

    test('marks ENODEV, ENOENT and ETIMEDOUT as deviceUnavailable', () async {
      for (final code in [2, 19, 110]) {
        final led = LinuxLed(
          exists: (_) => true,
          readFile: (_) async => '100',
          writeFile: (path, _) async => throw FileSystemException(
            'writeFrom failed',
            path,
            OSError('gone', code),
          ),
        );
        await expectLater(
          led.setColor(LedColor.white),
          throwsA(
            isA<LedException>().having(
              (e) => e.deviceUnavailable,
              'deviceUnavailable',
              isTrue,
            ),
          ),
        );
        await expectLater(
          led.setOff(),
          throwsA(
            isA<LedException>().having(
              (e) => e.deviceUnavailable,
              'deviceUnavailable',
              isTrue,
            ),
          ),
        );
      }
    });

    test(
      'discovers joystick_rings LED dynamically under /sys/class/leds',
      () async {
        const goS = '/sys/class/leds/go_s:rgb:joystick_rings';
        final writes = <String, String>{};
        final existing = <String>{
          '/sys/class/leds/kbd:rgb:backlight/enabled',
          '/sys/class/leds/kbd:rgb:backlight/multi_intensity',
          '$goS/enabled',
          '$goS/multi_intensity',
        };
        final led = LinuxLed(
          listDirs: (_) => const ['/sys/class/leds/kbd:rgb:backlight', goS],
          exists: existing.contains,
          readFile: (_) async => '100',
          writeFile: (path, value) async => writes[path] = value,
        );
        expect(led.isSupported, isTrue);
        await led.setOff();
        expect(writes, {'$goS/enabled': 'false'});
      },
    );
  });

  group('UnsupportedLed', () {
    test('is inert', () async {
      const led = UnsupportedLed();
      expect(led.isSupported, isFalse);
      await led.setOff();
      await led.setColor(LedColor.white);
      await led.dispose();
    });
  });

  group('resolveLedColor', () {
    const accent = Color.fromARGB(255, 0, 229, 255);
    const expectedAccent = LedColor(red: 0, green: 229, blue: 255);
    const lowBatteryRed = LedColor(red: 255, green: 32, blue: 32);
    const ecoGreen = LedColor(red: 48, green: 220, blue: 100);
    const chargingGreen = LedColor(red: 64, green: 230, blue: 120);
    const ecoActive = BatteryEcoActive(
      tdpWatts: 8,
      fpsLimit: 30,
      refreshRate: 60,
    );

    test('stays off when LedMode.off regardless of battery or eco state', () {
      expect(
        resolveLedColor(
          mode: LedMode.off,
          accent: accent,
          battery: const BatteryStatus(percent: 5),
          ecoState: ecoActive,
          lowBatteryWarningPercent: 15,
        ),
        isNull,
      );
      expect(
        resolveLedColor(
          mode: LedMode.off,
          accent: accent,
          battery: const BatteryStatus(
            percent: 50,
            charge: BatteryCharge.charging,
          ),
          lowBatteryWarningPercent: 15,
        ),
        isNull,
      );
    });

    test('low battery overrides eco, charging, accent, and white with red', () {
      expect(
        resolveLedColor(
          mode: LedMode.accent,
          accent: accent,
          battery: const BatteryStatus(percent: 15),
          ecoState: ecoActive,
          lowBatteryWarningPercent: 15,
        ),
        lowBatteryRed,
      );
      expect(
        resolveLedColor(
          mode: LedMode.white,
          accent: accent,
          battery: const BatteryStatus(percent: 10),
          lowBatteryWarningPercent: 15,
        ),
        lowBatteryRed,
      );
    });

    test('Eco Max overrides charging and accent with eco green', () {
      expect(
        resolveLedColor(
          mode: LedMode.accent,
          accent: accent,
          battery: const BatteryStatus(
            percent: 25,
            charge: BatteryCharge.charging,
          ),
          ecoState: ecoActive,
          lowBatteryWarningPercent: 15,
        ),
        ecoGreen,
      );
      expect(
        resolveLedColor(
          mode: LedMode.white,
          accent: accent,
          battery: const BatteryStatus(percent: 20),
          ecoState: ecoActive,
          lowBatteryWarningPercent: 15,
        ),
        ecoGreen,
      );
    });

    test('charging overrides accent and white with charging green', () {
      expect(
        resolveLedColor(
          mode: LedMode.accent,
          accent: accent,
          battery: const BatteryStatus(
            percent: 10,
            charge: BatteryCharge.charging,
          ),
          lowBatteryWarningPercent: 15,
        ),
        chargingGreen,
      );
      expect(
        resolveLedColor(
          mode: LedMode.white,
          accent: accent,
          battery: const BatteryStatus(
            percent: 60,
            charge: BatteryCharge.charging,
          ),
          lowBatteryWarningPercent: 15,
        ),
        chargingGreen,
      );
    });

    test('uses normal accent and white when discharging above threshold', () {
      expect(
        resolveLedColor(
          mode: LedMode.accent,
          accent: accent,
          battery: const BatteryStatus(percent: 50),
          lowBatteryWarningPercent: 15,
        ),
        expectedAccent,
      );
      expect(
        resolveLedColor(
          mode: LedMode.white,
          accent: accent,
          battery: const BatteryStatus(percent: 50),
          lowBatteryWarningPercent: 15,
        ),
        LedColor.white,
      );
      expect(
        resolveLedColor(
          mode: LedMode.accent,
          accent: accent,
          battery: const BatteryStatus(percent: 5),
        ),
        expectedAccent,
      );
    });

    test('stays normal accent and white when plugged in and full', () {
      expect(
        resolveLedColor(
          mode: LedMode.accent,
          accent: accent,
          battery: const BatteryStatus(
            percent: 100,
            charge: BatteryCharge.full,
          ),
          lowBatteryWarningPercent: 15,
        ),
        expectedAccent,
      );
      expect(
        resolveLedColor(
          mode: LedMode.white,
          accent: accent,
          battery: const BatteryStatus(
            percent: 100,
            charge: BatteryCharge.full,
          ),
          lowBatteryWarningPercent: 15,
        ),
        LedColor.white,
      );
    });
  });
}
