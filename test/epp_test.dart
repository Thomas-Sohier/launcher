import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:switch_launcher/src/providers/epp_providers.dart';

void main() {
  group('LinuxEpp', () {
    const base = '/sys/devices/system/cpu';
    const cpu0Pref = '$base/cpu0/cpufreq/energy_performance_preference';
    const cpu1Pref = '$base/cpu1/cpufreq/energy_performance_preference';
    const cpu0Avail =
        '$base/cpu0/cpufreq/energy_performance_available_preferences';

    test('reports unavailable when cpu0 EPP attribute is missing', () async {
      final epp = LinuxEpp(
        exists: (_) async => false,
        readFile: (_) async => '',
        writeFile: (_, _) async {},
        listCpuDirs: (_) async => const [],
      );
      expect(await epp.isAvailable(), isFalse);
      expect(await epp.read(), isNull);
    });

    test(
      'reports unavailable when cpu0 EPP attribute is not writable',
      () async {
        final epp = LinuxEpp(
          exists: (_) async => true,
          isWritable: (_) async => false,
          readFile: (_) async => 'balance_performance\n',
          writeFile: (_, _) async {},
          listCpuDirs: (_) async => const ['$base/cpu0'],
        );
        expect(await epp.isAvailable(), isFalse);
        expect(await epp.read(), isNull);
      },
    );

    test('reads available preferences and current value', () async {
      final files = <String, String>{
        cpu0Avail:
            'default performance balance_performance balance_power power custom dynamic\n',
        cpu0Pref: 'balance_performance\n',
      };
      final epp = LinuxEpp(
        exists: (path) async => files.containsKey(path),
        readFile: (path) async => files[path] ?? '',
        writeFile: (_, _) async {},
        listCpuDirs: (_) async => const ['$base/cpu0'],
      );
      expect(await epp.isAvailable(), isTrue);
      expect(await epp.availablePreferences(), const [
        'default',
        'performance',
        'balance_performance',
        'balance_power',
        'power',
        'dynamic',
      ]);
      expect(await epp.read(), 'balance_performance');
    });

    test('falls back to safe list when available file is missing', () async {
      final epp = LinuxEpp(
        exists: (path) async => path == cpu0Pref,
        readFile: (_) async => 'power\n',
        writeFile: (_, _) async {},
        listCpuDirs: (_) async => const ['$base/cpu0'],
      );
      expect(await epp.availablePreferences(), LinuxEpp.fallbackPreferences);
    });

    test('writes preference to all CPU cores', () async {
      final state = <String, String>{
        cpu0Avail: 'power balance_power balance_performance performance\n',
        cpu0Pref: 'balance_performance\n',
        cpu1Pref: 'balance_performance\n',
      };
      final writes = <String, String>{};
      final epp = LinuxEpp(
        exists: (path) async => state.containsKey(path),
        readFile: (path) async => state[path] ?? '',
        writeFile: (path, value) async {
          writes[path] = value;
          state[path] = '$value\n';
        },
        listCpuDirs: (_) async => const ['$base/cpu0', '$base/cpu1'],
      );
      await epp.setPreference('power');
      expect(writes, {cpu0Pref: 'power', cpu1Pref: 'power'});
    });

    test(
      'prefers cpufreq policy directories and rolls back on readback mismatch',
      () async {
        const policy0 = '$base/cpufreq/policy0/energy_performance_preference';
        const policy1 = '$base/cpufreq/policy1/energy_performance_preference';
        final state = <String, String>{
          cpu0Pref: 'balance_performance\n',
          cpu0Avail: 'power balance_performance performance\n',
          policy0: 'balance_performance\n',
          policy1: 'balance_performance\n',
        };
        final log = <(String, String)>[];
        final epp = LinuxEpp(
          exists: (path) async => state.containsKey(path),
          readFile: (path) async => state[path] ?? '',
          writeFile: (path, value) async {
            log.add((path, value));
            // Simulate policy1 silently refusing the new value on readback.
            if (path == policy1 && value == 'power') return;
            state[path] = '$value\n';
          },
          listPolicyDirs: (_) async => const [
            '$base/cpufreq/policy0',
            '$base/cpufreq/policy1',
          ],
        );
        await expectLater(
          epp.setPreference('power'),
          throwsA(isA<EppException>()),
        );
        // policy0 was written to 'power' then rolled back to 'balance_performance'.
        expect(state[policy0]?.trim(), 'balance_performance');
        expect(log, [
          (policy0, 'power'),
          (policy1, 'power'),
          (policy0, 'balance_performance'),
        ]);
      },
    );

    test('rejects unknown preferences without writing', () async {
      final writes = <String, String>{};
      final existing = <String>{cpu0Pref, cpu0Avail};
      final epp = LinuxEpp(
        exists: (path) async => existing.contains(path),
        readFile: (path) async =>
            path == cpu0Avail ? 'power balance_performance\n' : 'power\n',
        writeFile: (path, value) async => writes[path] = value,
        listCpuDirs: (_) async => const ['$base/cpu0'],
      );
      await expectLater(
        epp.setPreference('invalid_mode'),
        throwsA(isA<EppException>()),
      );
      expect(writes, isEmpty);
    });

    test('skips offline CPUs whose online file is 0', () async {
      final writes = <String, String>{};
      final epp = LinuxEpp(
        exists: (_) async => true,
        readFile: (path) async {
          if (path == cpu0Avail) return 'power balance_performance\n';
          if (path.endsWith('/cpu12/online')) return '0\n';
          if (path.endsWith('/online')) return '1\n';
          return '${writes[path] ?? 'performance'}\n';
        },
        writeFile: (path, value) async {
          if (path.contains('/cpu12/')) {
            throw const FileSystemException('writeFrom failed');
          }
          writes[path] = value;
        },
        listCpuDirs: (_) async => const ['$base/cpu0', '$base/cpu12'],
      );
      await epp.setPreference('balance_performance');
      expect(writes, {cpu0Pref: 'balance_performance'});
    });

    // An offline core keeps its `policyN` directory, but reads and writes fail
    // with EBUSY, and SysfsFs reports the failed read as null.
    test('skips the cpufreq policy of an offline core', () async {
      final fs = _OfflinePolicyFs(
        offline: '$base/cpufreq/policy12/energy_performance_preference',
        files: {
          cpu0Pref: 'performance\n',
          cpu0Avail: 'power balance_performance performance\n',
          '$base/cpufreq/policy0/energy_performance_preference':
              'performance\n',
        },
      );
      final epp = LinuxEpp(
        fs: fs,
        listPolicyDirs: (_) async => const [
          '$base/cpufreq/policy0',
          '$base/cpufreq/policy12',
        ],
      );
      await epp.setPreference('balance_performance');
      expect(
        fs.files['$base/cpufreq/policy0/energy_performance_preference'],
        'balance_performance',
      );
    });

    test('reports EBUSY from a policy that can still be read', () async {
      final epp = LinuxEpp(
        exists: (_) async => true,
        readFile: (path) async => path == cpu0Avail
            ? 'power balance_performance performance\n'
            : 'performance\n',
        writeFile: (path, _) async => throw FileSystemException(
          'writeFrom failed',
          path,
          const OSError('Device or resource busy', 16),
        ),
        listPolicyDirs: (_) async => const ['$base/cpufreq/policy0'],
      );
      await expectLater(
        epp.setPreference('power'),
        throwsA(isA<EppException>()),
      );
    });

    test('wraps FileSystemException in EppException', () async {
      final epp = LinuxEpp(
        exists: (_) async => true,
        readFile: (path) async => path == cpu0Avail
            ? 'power balance_performance\n'
            : throw const FileSystemException('Permission denied', cpu0Pref),
        writeFile: (_, _) async =>
            throw const FileSystemException('Permission denied', cpu0Pref),
        listCpuDirs: (_) async => const ['$base/cpu0'],
      );
      await expectLater(epp.read(), throwsA(isA<EppException>()));
      await expectLater(
        epp.setPreference('power'),
        throwsA(isA<EppException>()),
      );
    });
  });

  group('EppNotifier', () {
    test(
      'refresh and step cycle preferences and roll back on failure',
      () async {
        final fake = _FakeEppPort(
          options: const ['power', 'balance_power', 'balance_performance'],
          current: 'balance_power',
        );
        final container = ProviderContainer(
          overrides: [eppPortProvider.overrideWithValue(fake)],
        );
        addTearDown(container.dispose);

        await container.read(eppStateProvider.notifier).refresh();
        expect(container.read(eppStateProvider).isSupported, isTrue);
        expect(container.read(eppStateProvider).current, 'balance_power');

        await container.read(eppStateProvider.notifier).step(1);
        expect(fake.current, 'balance_performance');
        expect(container.read(eppStateProvider).current, 'balance_performance');

        fake.failNextWrite = true;
        await expectLater(
          container.read(eppStateProvider.notifier).step(1),
          throwsA(isA<EppException>()),
        );
        expect(container.read(eppStateProvider).current, 'balance_performance');
      },
    );
  });

  group('UnsupportedEpp', () {
    test('is inert', () async {
      const epp = UnsupportedEpp();
      expect(await epp.isAvailable(), isFalse);
      expect(await epp.availablePreferences(), isEmpty);
      expect(await epp.read(), isNull);
      await epp.setPreference('power');
      await epp.dispose();
    });
  });
}

class _FakeEppPort implements EppPort {
  _FakeEppPort({required this.options, required this.current});

  final List<String> options;
  String? current;
  bool failNextWrite = false;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<List<String>> availablePreferences() async => options;

  @override
  Future<String?> read() async => current;

  @override
  Future<void> setPreference(String pref) async {
    if (failNextWrite) {
      failNextWrite = false;
      throw const EppException('write refused');
    }
    current = pref;
  }

  @override
  Future<void> dispose() async {}
}

/// Sysfs where [offline] exists, but fails every read and write with EBUSY.
class _OfflinePolicyFs extends MemorySysfsFs {
  _OfflinePolicyFs({required this.offline, super.files});

  final String offline;

  @override
  Future<bool> exists(String path) async =>
      path == offline || await super.exists(path);

  @override
  Future<void> write(String path, String value) async {
    if (path == offline) {
      throw FileSystemException(
        'writeFrom failed',
        path,
        const OSError('Device or resource busy', 16),
      );
    }
    await super.write(path, value);
  }
}
