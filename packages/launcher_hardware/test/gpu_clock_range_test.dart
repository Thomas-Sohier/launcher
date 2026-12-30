import 'dart:io';

import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:test/test.dart';

class _RecordingSysfs extends MemorySysfsFs {
  _RecordingSysfs({super.files, super.readOnlyPaths, this.failOnWriteValue});

  final List<(String path, String value)> writes = [];
  final String? failOnWriteValue;

  @override
  Future<void> write(String path, String value) async {
    writes.add((path, value));
    if (failOnWriteValue != null && value == failOnWriteValue) {
      throw FileSystemException('Simulated write failure', path);
    }
    // Keep pp_od_clk_voltage readable across OD commands during tests.
    if (path.endsWith('pp_od_clk_voltage')) return;
    await super.write(path, value);
  }
}

const _sampleOdClkVoltage = '''
OD_SCLK:
0:        800Mhz
1:       2700Mhz
OD_RANGE:
SCLK:     800Mhz       2700Mhz
''';

void main() {
  const card0Device = '/sys/class/drm/card0/device';
  const perfLevelPath = '$card0Device/power_dpm_force_performance_level';
  const odPath = '$card0Device/pp_od_clk_voltage';

  group('GpuClockBounds', () {
    test('value equality and hashCode', () {
      const a = GpuClockBounds(
        minMhz: 800,
        maxMhz: 2700,
        currentMinMhz: 1000,
        currentMaxMhz: 2200,
        manual: true,
      );
      const b = GpuClockBounds(
        minMhz: 800,
        maxMhz: 2700,
        currentMinMhz: 1000,
        currentMaxMhz: 2200,
        manual: true,
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });
  });

  group('UnsupportedGpuClockRange', () {
    test('is inert and reports unavailable', () async {
      const port = UnsupportedGpuClockRange();
      expect(await port.isAvailable(), isFalse);
      expect(await port.read(), isNull);
      await port.setRange(minMhz: 1000, maxMhz: 2000);
      await port.setRange();
      await port.dispose();
    });
  });

  group('LinuxGpuClockRange', () {
    test(
      'discovers writable AMD DRM card and parses pp_od_clk_voltage',
      () async {
        final fs = _RecordingSysfs(
          files: {
            '/sys/class/drm/card0-eDP-1/status': 'connected\n',
            perfLevelPath: 'auto\n',
            odPath: _sampleOdClkVoltage,
          },
        );
        final port = LinuxGpuClockRange(fs: fs);

        expect(await port.isAvailable(), isTrue);
        expect(
          await port.read(),
          const GpuClockBounds(
            minMhz: 800,
            maxMhz: 2700,
            currentMinMhz: 800,
            currentMaxMhz: 2700,
          ),
        );
      },
    );

    test(
      'writes manual -> s 0 -> s 1 -> c sequence and clamps bounds',
      () async {
        final fs = _RecordingSysfs(
          files: {perfLevelPath: 'auto\n', odPath: _sampleOdClkVoltage},
        );
        final port = LinuxGpuClockRange(fs: fs);

        await port.setRange(minMhz: 1200, maxMhz: 2200);
        expect(fs.writes, [
          (perfLevelPath, 'manual'),
          (odPath, 's 0 1200'),
          (odPath, 's 1 2200'),
          (odPath, 'c'),
        ]);

        // Clamping outside hardware range [800, 2700].
        fs.writes.clear();
        await port.setRange(minMhz: 400, maxMhz: 3500);
        expect(fs.writes, [
          (perfLevelPath, 'manual'),
          (odPath, 's 0 800'),
          (odPath, 's 1 2700'),
          (odPath, 'c'),
        ]);

        // Setting only maxMhz defaults minMhz to hardware min.
        fs.writes.clear();
        await port.setRange(maxMhz: 1800);
        expect(fs.writes, [
          (perfLevelPath, 'manual'),
          (odPath, 's 0 800'),
          (odPath, 's 1 1800'),
          (odPath, 'c'),
        ]);
      },
    );

    test(
      'resets to auto with r -> c -> auto when both min and max are null',
      () async {
        final fs = _RecordingSysfs(
          files: {perfLevelPath: 'manual\n', odPath: _sampleOdClkVoltage},
        );
        final port = LinuxGpuClockRange(fs: fs);

        await port.setRange();
        expect(fs.writes, [
          (odPath, 'r'),
          (odPath, 'c'),
          (perfLevelPath, 'auto'),
        ]);
        expect(fs.files[perfLevelPath], 'auto');
      },
    );

    test('rejects minMhz > maxMhz without writing', () async {
      final fs = _RecordingSysfs(
        files: {perfLevelPath: 'auto\n', odPath: _sampleOdClkVoltage},
      );
      final port = LinuxGpuClockRange(fs: fs);

      await expectLater(
        () => port.setRange(minMhz: 2000, maxMhz: 1500),
        throwsA(isA<GpuClockRangeException>()),
      );
      expect(fs.writes, isEmpty);
    });

    test('rolls back with r -> c -> previousLevel on write failure', () async {
      final fs = _RecordingSysfs(
        files: {perfLevelPath: 'auto\n', odPath: _sampleOdClkVoltage},
        failOnWriteValue: 's 1 2000',
      );
      final port = LinuxGpuClockRange(fs: fs);

      await expectLater(
        () => port.setRange(minMhz: 1000, maxMhz: 2000),
        throwsA(isA<GpuClockRangeException>()),
      );
      expect(fs.writes.sublist(fs.writes.length - 3), [
        (odPath, 'r'),
        (odPath, 'c'),
        (perfLevelPath, 'auto'),
      ]);
    });

    test(
      'reports unavailable when pp_od_clk_voltage is empty or lacks OD_RANGE',
      () async {
        final emptyFs = _RecordingSysfs(
          files: {perfLevelPath: 'auto\n', odPath: '\n'},
        );
        final emptyPort = LinuxGpuClockRange(fs: emptyFs);
        expect(await emptyPort.isAvailable(), isFalse);
        expect(await emptyPort.read(), isNull);
        await expectLater(
          () => emptyPort.setRange(minMhz: 1000, maxMhz: 2000),
          throwsA(isA<GpuClockRangeException>()),
        );

        final noRangeFs = _RecordingSysfs(
          files: {
            perfLevelPath: 'auto\n',
            odPath: 'OD_SCLK:\n0: 800Mhz\n1: 2700Mhz\n',
          },
        );
        final noRangePort = LinuxGpuClockRange(fs: noRangeFs);
        expect(await noRangePort.isAvailable(), isFalse);
      },
    );

    test(
      'reports unavailable when sysfs files are read-only or missing',
      () async {
        final fs = _RecordingSysfs(
          files: {perfLevelPath: 'auto\n', odPath: _sampleOdClkVoltage},
          readOnlyPaths: {odPath},
        );
        final port = LinuxGpuClockRange(fs: fs);

        expect(await port.isAvailable(), isFalse);
        expect(await port.read(), isNull);
        await expectLater(
          () => port.setRange(minMhz: 1000, maxMhz: 2000),
          throwsA(isA<GpuClockRangeException>()),
        );
      },
    );
  });
}
