import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/quick_menu/application/epp_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/linux_epp.dart';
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
        exists: (_) => false,
        readFile: (_) async => '',
        writeFile: (_, _) async {},
        listCpuDirs: (_) async => const [],
      );
      expect(epp.isAvailable(), isFalse);
      expect(await epp.read(), isNull);
    });

    test(
      'reports unavailable when cpu0 EPP attribute is not writable',
      () async {
        final epp = LinuxEpp(
          exists: (_) => true,
          isWritable: (_) => false,
          readFile: (_) async => 'balance_performance\n',
          writeFile: (_, _) async {},
          listCpuDirs: (_) async => const ['$base/cpu0'],
        );
        expect(epp.isAvailable(), isFalse);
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
        exists: files.containsKey,
        readFile: (path) async => files[path] ?? '',
        writeFile: (_, _) async {},
        listCpuDirs: (_) async => const ['$base/cpu0'],
      );
      expect(epp.isAvailable(), isTrue);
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
        exists: (path) => path == cpu0Pref,
        readFile: (_) async => 'power\n',
        writeFile: (_, _) async {},
        listCpuDirs: (_) async => const ['$base/cpu0'],
      );
      expect(await epp.availablePreferences(), LinuxEpp.fallbackPreferences);
    });

    test('writes preference to all CPU cores', () async {
      final writes = <String, String>{};
      final existing = <String>{cpu0Pref, cpu1Pref, cpu0Avail};
      final epp = LinuxEpp(
        exists: existing.contains,
        readFile: (path) async => path == cpu0Avail
            ? 'power balance_power balance_performance performance\n'
            : 'balance_performance\n',
        writeFile: (path, value) async => writes[path] = value,
        listCpuDirs: (_) async => const ['$base/cpu0', '$base/cpu1'],
      );
      await epp.setPreference('power');
      expect(writes, {cpu0Pref: 'power', cpu1Pref: 'power'});
    });

    test('rejects unknown preferences without writing', () async {
      final writes = <String, String>{};
      final existing = <String>{cpu0Pref, cpu0Avail};
      final epp = LinuxEpp(
        exists: existing.contains,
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
        exists: (_) => true,
        readFile: (path) async {
          if (path == cpu0Avail) return 'power balance_performance\n';
          if (path.endsWith('/cpu12/online')) return '0\n';
          if (path.endsWith('/online')) return '1\n';
          return 'performance\n';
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

    test('wraps FileSystemException in EppException', () async {
      final epp = LinuxEpp(
        exists: (_) => true,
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
      expect(epp.isAvailable(), isFalse);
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
  bool isAvailable() => true;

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
