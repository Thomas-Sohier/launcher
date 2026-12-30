import 'dart:io';

import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:test/test.dart';

class _FailingWriteSysfs extends MemorySysfsFs {
  _FailingWriteSysfs({
    super.files,
    this.failPath,
    this.corruptReadbackPath,
    this.clampedReadbackKhz,
  });

  final String? failPath;
  final String? corruptReadbackPath;
  final int? clampedReadbackKhz;

  @override
  Future<void> write(String path, String value) async {
    if (path == failPath) {
      throw FileSystemException('Write failed', path);
    }
    if (path == corruptReadbackPath) {
      await super.write(path, '9999999');
      return;
    }
    if (clampedReadbackKhz != null) {
      final requested = int.tryParse(value.trim());
      if (requested != null && requested > clampedReadbackKhz!) {
        await super.write(path, '$clampedReadbackKhz');
        return;
      }
    }
    await super.write(path, value);
  }
}

void main() {
  group('CpuFreqRange', () {
    test('value equality, hashCode and isCapped', () {
      const uncapped = CpuFreqRange(
        minMhz: 400,
        maxMhz: 5100,
        currentMaxMhz: 5100,
      );
      const uncapped2 = CpuFreqRange(
        minMhz: 400,
        maxMhz: 5100,
        currentMaxMhz: 5100,
      );
      const capped = CpuFreqRange(
        minMhz: 400,
        maxMhz: 5100,
        currentMaxMhz: 3200,
      );

      expect(uncapped, equals(uncapped2));
      expect(uncapped.hashCode, equals(uncapped2.hashCode));
      expect(uncapped.isCapped, isFalse);
      expect(capped.isCapped, isTrue);
      expect(uncapped, isNot(equals(capped)));
    });
  });

  group('UnsupportedCpuFreq', () {
    test('is inert and reports unavailable', () async {
      const port = UnsupportedCpuFreq();
      expect(await port.isAvailable(), isFalse);
      expect(await port.read(), isNull);
      await port.setMaxFreqMhz(3000);
      await port.setMaxFreqMhz(null);
      await port.dispose();
    });
  });

  group('LinuxCpuFreq', () {
    test('reads and writes cpufreq policy* directories in kHz', () async {
      final fs = MemorySysfsFs(
        files: {
          '/sys/devices/system/cpu/cpufreq/policy0/cpuinfo_min_freq':
              '400000\n',
          '/sys/devices/system/cpu/cpufreq/policy0/cpuinfo_max_freq':
              '5100000\n',
          '/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq':
              '5100000\n',
          '/sys/devices/system/cpu/cpufreq/policy1/cpuinfo_min_freq':
              '400000\n',
          '/sys/devices/system/cpu/cpufreq/policy1/cpuinfo_max_freq':
              '5100000\n',
          '/sys/devices/system/cpu/cpufreq/policy1/scaling_max_freq':
              '5100000\n',
        },
      );
      final port = LinuxCpuFreq(fs: fs);

      expect(await port.isAvailable(), isTrue);
      expect(
        await port.read(),
        const CpuFreqRange(minMhz: 400, maxMhz: 5100, currentMaxMhz: 5100),
      );

      await port.setMaxFreqMhz(3200);
      expect(
        fs.files['/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq'],
        '3200000',
      );
      expect(
        fs.files['/sys/devices/system/cpu/cpufreq/policy1/scaling_max_freq'],
        '3200000',
      );
      expect(
        await port.read(),
        const CpuFreqRange(minMhz: 400, maxMhz: 5100, currentMaxMhz: 3200),
      );

      // Clamp below min and above max.
      await port.setMaxFreqMhz(100);
      expect(
        fs.files['/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq'],
        '400000',
      );

      await port.setMaxFreqMhz(9999);
      expect(
        fs.files['/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq'],
        '5100000',
      );

      // Cap then restore via null (Auto).
      await port.setMaxFreqMhz(2800);
      await port.setMaxFreqMhz(null);
      expect(
        fs.files['/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq'],
        '5100000',
      );
      expect(
        fs.files['/sys/devices/system/cpu/cpufreq/policy1/scaling_max_freq'],
        '5100000',
      );
    });

    test('falls back to cpu*/cpufreq and skips offline CPUs', () async {
      final fs = MemorySysfsFs(
        files: {
          '/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_min_freq': '400000\n',
          '/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq': '4800000\n',
          '/sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq': '4800000\n',
          '/sys/devices/system/cpu/cpu1/online': '0\n',
          '/sys/devices/system/cpu/cpu1/cpufreq/cpuinfo_min_freq': '400000\n',
          '/sys/devices/system/cpu/cpu1/cpufreq/cpuinfo_max_freq': '4800000\n',
          '/sys/devices/system/cpu/cpu1/cpufreq/scaling_max_freq': '4800000\n',
        },
      );
      final port = LinuxCpuFreq(fs: fs);

      expect(await port.isAvailable(), isTrue);
      await port.setMaxFreqMhz(3000);
      expect(
        fs.files['/sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq'],
        '3000000',
      );
      // Offline cpu1 was skipped and remains untouched.
      expect(
        fs.files['/sys/devices/system/cpu/cpu1/cpufreq/scaling_max_freq'],
        '4800000\n',
      );
    });

    test('reports unavailable when scaling_max_freq is read-only', () async {
      final fs = MemorySysfsFs(
        files: {
          '/sys/devices/system/cpu/cpufreq/policy0/cpuinfo_min_freq':
              '400000\n',
          '/sys/devices/system/cpu/cpufreq/policy0/cpuinfo_max_freq':
              '5100000\n',
          '/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq':
              '5100000\n',
        },
        readOnlyPaths: {
          '/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq',
        },
      );
      final port = LinuxCpuFreq(fs: fs);

      expect(await port.isAvailable(), isFalse);
      expect(await port.read(), isNull);
      await expectLater(
        () => port.setMaxFreqMhz(3000),
        throwsA(isA<CpuFreqException>()),
      );
    });

    test(
      'accepts kernel-clamped readback within hardware bounds (e.g. boost off)',
      () async {
        // Simulates amd-pstate-epp clamping scaling_max_freq to nominal
        // 3300 MHz when cpuBoost is false.
        final fs = _FailingWriteSysfs(
          files: {
            '/sys/devices/system/cpu/cpufreq/policy0/cpuinfo_min_freq':
                '400000\n',
            '/sys/devices/system/cpu/cpufreq/policy0/cpuinfo_max_freq':
                '5100000\n',
            '/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq':
                '2800000\n',
          },
          clampedReadbackKhz: 3300000,
        );
        final port = LinuxCpuFreq(fs: fs);

        await port.setMaxFreqMhz(4500);
        expect(
          fs.files['/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq'],
          '3300000',
        );
      },
    );

    test(
      'skips offline cpufreq/policyN via cpuN/online and affected_cpus',
      () async {
        final fs = MemorySysfsFs(
          files: {
            '/sys/devices/system/cpu/cpufreq/policy0/cpuinfo_min_freq':
                '400000\n',
            '/sys/devices/system/cpu/cpufreq/policy0/cpuinfo_max_freq':
                '5100000\n',
            '/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq':
                '5100000\n',
            // policy1 has no affected_cpus, but cpu1/online is 0.
            '/sys/devices/system/cpu/cpu1/online': '0\n',
            '/sys/devices/system/cpu/cpufreq/policy1/cpuinfo_min_freq':
                '400000\n',
            '/sys/devices/system/cpu/cpufreq/policy1/cpuinfo_max_freq':
                '5100000\n',
            '/sys/devices/system/cpu/cpufreq/policy1/scaling_max_freq':
                '5100000\n',
            // policy2 has affected_cpus listing cpu2 and cpu3, both offline.
            '/sys/devices/system/cpu/cpu2/online': '0\n',
            '/sys/devices/system/cpu/cpu3/online': '0\n',
            '/sys/devices/system/cpu/cpufreq/policy2/affected_cpus': '2 3\n',
            '/sys/devices/system/cpu/cpufreq/policy2/cpuinfo_min_freq':
                '400000\n',
            '/sys/devices/system/cpu/cpufreq/policy2/cpuinfo_max_freq':
                '5100000\n',
            '/sys/devices/system/cpu/cpufreq/policy2/scaling_max_freq':
                '5100000\n',
          },
        );
        final port = LinuxCpuFreq(fs: fs);

        expect(await port.isAvailable(), isTrue);
        await port.setMaxFreqMhz(3000);

        expect(
          fs.files['/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq'],
          '3000000',
        );
        expect(
          fs.files['/sys/devices/system/cpu/cpufreq/policy1/scaling_max_freq'],
          '5100000\n',
        );
        expect(
          fs.files['/sys/devices/system/cpu/cpufreq/policy2/scaling_max_freq'],
          '5100000\n',
        );
      },
    );

    test('rolls back earlier policies on write failure', () async {
      final fs = _FailingWriteSysfs(
        files: {
          '/sys/devices/system/cpu/cpufreq/policy0/cpuinfo_min_freq':
              '400000\n',
          '/sys/devices/system/cpu/cpufreq/policy0/cpuinfo_max_freq':
              '5100000\n',
          '/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq':
              '5100000\n',
          '/sys/devices/system/cpu/cpufreq/policy1/cpuinfo_min_freq':
              '400000\n',
          '/sys/devices/system/cpu/cpufreq/policy1/cpuinfo_max_freq':
              '5100000\n',
          '/sys/devices/system/cpu/cpufreq/policy1/scaling_max_freq':
              '5100000\n',
        },
        failPath: '/sys/devices/system/cpu/cpufreq/policy1/scaling_max_freq',
      );
      final port = LinuxCpuFreq(fs: fs);

      await expectLater(
        () => port.setMaxFreqMhz(3000),
        throwsA(isA<CpuFreqException>()),
      );
      // Policy 0 was rolled back to its original value.
      expect(
        fs.files['/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq'],
        '5100000',
      );
    });

    test('rolls back on readback mismatch', () async {
      final fs = _FailingWriteSysfs(
        files: {
          '/sys/devices/system/cpu/cpufreq/policy0/cpuinfo_min_freq':
              '400000\n',
          '/sys/devices/system/cpu/cpufreq/policy0/cpuinfo_max_freq':
              '5100000\n',
          '/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq':
              '5100000\n',
          '/sys/devices/system/cpu/cpufreq/policy1/cpuinfo_min_freq':
              '400000\n',
          '/sys/devices/system/cpu/cpufreq/policy1/cpuinfo_max_freq':
              '5100000\n',
          '/sys/devices/system/cpu/cpufreq/policy1/scaling_max_freq':
              '5100000\n',
        },
        corruptReadbackPath:
            '/sys/devices/system/cpu/cpufreq/policy1/scaling_max_freq',
      );
      final port = LinuxCpuFreq(fs: fs);

      await expectLater(
        () => port.setMaxFreqMhz(3000),
        throwsA(isA<CpuFreqException>()),
      );
      expect(
        fs.files['/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq'],
        '5100000',
      );
    });
  });
}
