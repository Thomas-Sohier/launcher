import 'dart:io';

import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:test/test.dart';

class _RecordingSysfs extends MemorySysfsFs {
  _RecordingSysfs({super.files, this.failPath});

  final List<(String path, String value)> writes = [];
  final String? failPath;

  @override
  Future<void> write(String path, String value) async {
    writes.add((path, value));
    if (path == failPath) {
      throw FileSystemException('Write error', path);
    }
    await super.write(path, value);
  }
}

void main() {
  const attrBase = '/sys/class/firmware-attributes/lenovo-wmi-other/attributes';

  group('ApuPower value types', () {
    test('ApuPowerCapabilities equality, defaults and isSupported', () {
      expect(ApuPowerCapabilities.unsupported.isSupported, isFalse);
      expect(ApuPowerCapabilities.unsupported.minWatts, 5);
      expect(ApuPowerCapabilities.unsupported.maxWatts, 43);
      expect(ApuPowerCapabilities.unsupported.minTempC, 65);
      expect(ApuPowerCapabilities.unsupported.maxTempC, 95);

      const a = ApuPowerCapabilities(supportsSppt: true, maxWatts: 30);
      const b = ApuPowerCapabilities(supportsSppt: true, maxWatts: 30);
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a.isSupported, isTrue);
    });

    test('ApuPowerLimits equality and hashCode', () {
      const a = ApuPowerLimits(
        splWatts: 15,
        spptWatts: 20,
        fpptWatts: 25,
        thermalLimitC: 85,
      );
      const b = ApuPowerLimits(
        splWatts: 15,
        spptWatts: 20,
        fpptWatts: 25,
        thermalLimitC: 85,
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });
  });

  group('UnsupportedApuPower', () {
    test('returns unsupported and is inert', () async {
      const port = UnsupportedApuPower();
      expect(await port.capabilities(), ApuPowerCapabilities.unsupported);
      expect(await port.read(), isNull);
      await port.apply(
        splWatts: 15,
        spptWatts: 20,
        fpptWatts: 25,
        thermalLimitC: 85,
      );
      await port.dispose();
    });
  });

  group('LinuxApuPower (sysfs firmware-attributes)', () {
    test(
      'detects capabilities, reads bounds, reads and writes values',
      () async {
        final fs = MemorySysfsFs(
          files: {
            '$attrBase/ppt_pl1_spl/current_value': '15\n',
            '$attrBase/ppt_pl1_spl/min_value': '5\n',
            '$attrBase/ppt_pl1_spl/max_value': '30\n',
            '$attrBase/ppt_pl2_sppt/current_value': '20\n',
            '$attrBase/ppt_pl2_sppt/min_value': '5\n',
            '$attrBase/ppt_pl2_sppt/max_value': '35\n',
            '$attrBase/ppt_pl3_fppt/current_value': '25\n',
            '$attrBase/ppt_pl3_fppt/min_value': '5\n',
            '$attrBase/ppt_pl3_fppt/max_value': '43\n',
            '$attrBase/tctl_temp/current_value': '85\n',
            '$attrBase/tctl_temp/min_value': '60\n',
            '$attrBase/tctl_temp/max_value': '95\n',
          },
        );
        final probe = ProgramProbe(
          environment: const {},
          exists: (_) async => false,
        );
        final port = LinuxApuPower(fs: fs, probe: probe);

        final caps = await port.capabilities();
        expect(
          caps,
          const ApuPowerCapabilities(
            supportsSppt: true,
            supportsFppt: true,
            supportsThermalLimit: true,
            minSplWatts: 5,
            maxSplWatts: 30,
            minSpptWatts: 5,
            maxSpptWatts: 35,
            minFpptWatts: 5,
            maxFpptWatts: 43,
            minTempC: 60,
          ),
        );
        expect(caps.effectiveMaxSplWatts, 30);
        expect(caps.effectiveMaxSpptWatts, 35);
        expect(caps.effectiveMaxFpptWatts, 43);

        expect(
          await port.read(),
          const ApuPowerLimits(
            splWatts: 15,
            spptWatts: 20,
            fpptWatts: 25,
            thermalLimitC: 85,
          ),
        );

        await port.apply(
          splWatts: 18,
          spptWatts: 22,
          fpptWatts: 28,
          thermalLimitC: 80,
        );
        expect(fs.files['$attrBase/ppt_pl1_spl/current_value'], '18');
        expect(fs.files['$attrBase/ppt_pl2_sppt/current_value'], '22');
        expect(fs.files['$attrBase/ppt_pl3_fppt/current_value'], '28');
        expect(fs.files['$attrBase/tctl_temp/current_value'], '80');
      },
    );

    test('enforces spl <= sppt <= fppt and clamps thermal limit', () async {
      final fs = MemorySysfsFs(
        files: {
          '$attrBase/ppt_pl1_spl/current_value': '15\n',
          '$attrBase/ppt_pl2_sppt/current_value': '20\n',
          '$attrBase/ppt_pl3_fppt/current_value': '25\n',
          '$attrBase/cpu_temp_limit/current_value': '85\n',
        },
      );
      final probe = ProgramProbe(
        environment: const {},
        exists: (_) async => false,
      );
      final port = LinuxApuPower(fs: fs, probe: probe);

      // sppt < spl and fppt < sppt, thermal out of bounds.
      await port.apply(
        splWatts: 25,
        spptWatts: 18,
        fpptWatts: 12,
        thermalLimitC: 110,
      );
      expect(fs.files['$attrBase/ppt_pl1_spl/current_value']?.trim(), '25');
      expect(fs.files['$attrBase/ppt_pl2_sppt/current_value']?.trim(), '25');
      expect(fs.files['$attrBase/ppt_pl3_fppt/current_value']?.trim(), '25');
      expect(fs.files['$attrBase/cpu_temp_limit/current_value']?.trim(), '95');

      // Below min bounds.
      await port.apply(splWatts: 1, thermalLimitC: 30);
      expect(fs.files['$attrBase/ppt_pl1_spl/current_value'], '5');
      expect(fs.files['$attrBase/cpu_temp_limit/current_value'], '65');
    });

    test('clamps each tier to its own min_value and max_value', () async {
      final fs = _RecordingSysfs(
        files: {
          '$attrBase/ppt_pl1_spl/current_value': '15\n',
          '$attrBase/ppt_pl1_spl/min_value': '5\n',
          '$attrBase/ppt_pl1_spl/max_value': '30\n',
          '$attrBase/ppt_pl2_sppt/current_value': '20\n',
          '$attrBase/ppt_pl2_sppt/min_value': '8\n',
          '$attrBase/ppt_pl2_sppt/max_value': '35\n',
          '$attrBase/ppt_pl3_fppt/current_value': '25\n',
          '$attrBase/ppt_pl3_fppt/min_value': '10\n',
          '$attrBase/ppt_pl3_fppt/max_value': '43\n',
        },
      );
      final probe = ProgramProbe(
        environment: const {},
        exists: (_) async => false,
      );
      final port = LinuxApuPower(fs: fs, probe: probe);

      // Requesting 43 W across all tiers clamps SPL to 30 and sPPT to 35
      // instead of writing 43 W to a 30 W attribute (which causes EINVAL).
      await port.apply(splWatts: 43, spptWatts: 43, fpptWatts: 43);
      expect(fs.files['$attrBase/ppt_pl1_spl/current_value'], '30');
      expect(fs.files['$attrBase/ppt_pl2_sppt/current_value'], '35');
      expect(fs.files['$attrBase/ppt_pl3_fppt/current_value'], '43');

      // Below per-tier minimums clamps to each tier's own min_value.
      await port.apply(splWatts: 1, spptWatts: 1, fpptWatts: 1);
      expect(fs.files['$attrBase/ppt_pl1_spl/current_value'], '5');
      expect(fs.files['$attrBase/ppt_pl2_sppt/current_value'], '8');
      expect(fs.files['$attrBase/ppt_pl3_fppt/current_value'], '10');
    });

    test(
      'writes fPPT -> sPPT -> SPL when raising and SPL -> sPPT -> fPPT when lowering',
      () async {
        final fs = _RecordingSysfs(
          files: {
            '$attrBase/ppt_pl1_spl/current_value': '15\n',
            '$attrBase/ppt_pl2_sppt/current_value': '20\n',
            '$attrBase/ppt_pl3_fppt/current_value': '25\n',
          },
        );
        final probe = ProgramProbe(
          environment: const {},
          exists: (_) async => false,
        );
        final port = LinuxApuPower(fs: fs, probe: probe);

        // Raising: fPPT -> sPPT -> SPL.
        await port.apply(splWatts: 25, spptWatts: 30, fpptWatts: 38);
        expect(fs.writes, [
          ('$attrBase/ppt_pl3_fppt/current_value', '38'),
          ('$attrBase/ppt_pl2_sppt/current_value', '30'),
          ('$attrBase/ppt_pl1_spl/current_value', '25'),
        ]);

        // Lowering: SPL -> sPPT -> fPPT.
        fs.writes.clear();
        await port.apply(splWatts: 10, spptWatts: 15, fpptWatts: 20);
        expect(fs.writes, [
          ('$attrBase/ppt_pl1_spl/current_value', '10'),
          ('$attrBase/ppt_pl2_sppt/current_value', '15'),
          ('$attrBase/ppt_pl3_fppt/current_value', '20'),
        ]);
      },
    );

    test('rolls back earlier sysfs writes on failure', () async {
      final fs = _RecordingSysfs(
        files: {
          '$attrBase/ppt_pl1_spl/current_value': '15\n',
          '$attrBase/ppt_pl2_sppt/current_value': '20\n',
          '$attrBase/ppt_pl3_fppt/current_value': '25\n',
        },
        failPath: '$attrBase/ppt_pl1_spl/current_value',
      );
      final probe = ProgramProbe(
        environment: const {},
        exists: (_) async => false,
      );
      final port = LinuxApuPower(fs: fs, probe: probe);

      // Raising writes fPPT -> sPPT -> SPL, so failing on SPL rolls back
      // both sPPT and fPPT.
      await expectLater(
        () => port.apply(splWatts: 20, spptWatts: 25, fpptWatts: 30),
        throwsA(isA<ApuPowerException>()),
      );
      expect(fs.files['$attrBase/ppt_pl3_fppt/current_value'], '25');
      expect(fs.files['$attrBase/ppt_pl2_sppt/current_value'], '20');
    });
  });

  group('LinuxApuPower (ryzenadj fallback)', () {
    test(
      'falls back to ryzenadj with fixed argv when sysfs unavailable',
      () async {
        final calls = <List<String>>[];
        final fs = MemorySysfsFs();
        final probe = ProgramProbe(
          environment: const {'PATH': '/usr/bin'},
          exists: (path) async => path == '/usr/bin/ryzenadj',
        );
        final port = LinuxApuPower(
          fs: fs,
          probe: probe,
          runCommand: (exe, args) async {
            calls.add([exe, ...args]);
            return ProcessResult(1, 0, '', '');
          },
        );

        final caps = await port.capabilities();
        expect(caps.isSupported, isTrue);
        expect(caps.supportsSppt, isTrue);
        expect(caps.supportsFppt, isTrue);
        expect(caps.supportsThermalLimit, isTrue);
        expect(await port.read(), isNull);
        expect(calls, [
          ['ryzenadj', '--info'],
        ]);
        calls.clear();

        await port.apply(
          splWatts: 15,
          spptWatts: 20,
          fpptWatts: 25,
          thermalLimitC: 85,
        );
        expect(calls, [
          [
            'ryzenadj',
            '--stapm-limit=15000',
            '--slow-limit=20000',
            '--fast-limit=25000',
            '--tctl-temp=85',
          ],
        ]);

        // Only non-null arguments are passed.
        calls.clear();
        await port.apply(spptWatts: 18);
        expect(calls, [
          ['ryzenadj', '--slow-limit=18000'],
        ]);
      },
    );

    test('falls back to ryzenadj when sysfs only has SPL writable', () async {
      final calls = <List<String>>[];
      final fs = MemorySysfsFs(
        files: {'$attrBase/ppt_pl1_spl/current_value': '15\n'},
      );
      final probe = ProgramProbe(
        environment: const {'PATH': '/usr/bin'},
        exists: (path) async => path == '/usr/bin/ryzenadj',
      );
      final port = LinuxApuPower(
        fs: fs,
        probe: probe,
        ryzenadjUsable: () async => true,
        runCommand: (exe, args) async {
          calls.add([exe, ...args]);
          return ProcessResult(1, 0, '', '');
        },
      );

      final caps = await port.capabilities();
      expect(caps.isSupported, isTrue);
      expect(caps.supportsSppt, isTrue);
      expect(caps.supportsFppt, isTrue);
      expect(caps.supportsThermalLimit, isTrue);

      await port.apply(splWatts: 15, spptWatts: 20, fpptWatts: 25);
      expect(calls, [
        [
          'ryzenadj',
          '--stapm-limit=15000',
          '--slow-limit=20000',
          '--fast-limit=25000',
        ],
      ]);
    });

    test(
      'reports unsupported when ryzenadj lacks privileges (ryzenadj --info fails)',
      () async {
        final fs = MemorySysfsFs();
        final probe = ProgramProbe(
          environment: const {'PATH': '/usr/bin'},
          exists: (path) async => path == '/usr/bin/ryzenadj',
        );
        final port = LinuxApuPower(
          fs: fs,
          probe: probe,
          runCommand: (_, _) async =>
              ProcessResult(1, 1, '', 'Unable to get PCI handle'),
        );

        expect(await port.capabilities(), ApuPowerCapabilities.unsupported);
        await expectLater(
          () => port.apply(splWatts: 15),
          throwsA(isA<ApuPowerException>()),
        );
      },
    );

    test('wraps ryzenadj failure in ApuPowerException', () async {
      final fs = MemorySysfsFs();
      final probe = ProgramProbe(
        environment: const {'PATH': '/usr/bin'},
        exists: (path) async => path == '/usr/bin/ryzenadj',
      );
      final port = LinuxApuPower(
        fs: fs,
        probe: probe,
        ryzenadjUsable: () async => true,
        runCommand: (_, _) async =>
            ProcessResult(1, 1, '', 'permission denied'),
      );

      await expectLater(
        () => port.apply(splWatts: 15),
        throwsA(
          isA<ApuPowerException>().having(
            (e) => e.message,
            'message',
            contains('permission denied'),
          ),
        ),
      );
    });

    test(
      'throws ApuPowerException when neither backend is available',
      () async {
        final fs = MemorySysfsFs();
        final probe = ProgramProbe(
          environment: const {},
          exists: (_) async => false,
        );
        final port = LinuxApuPower(fs: fs, probe: probe);

        expect(await port.capabilities(), ApuPowerCapabilities.unsupported);
        await expectLater(
          () => port.apply(splWatts: 15),
          throwsA(isA<ApuPowerException>()),
        );
      },
    );
  });
}
