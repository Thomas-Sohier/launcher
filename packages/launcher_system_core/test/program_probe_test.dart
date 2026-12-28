import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:test/test.dart';

void main() {
  group('ProgramProbe', () {
    test('searches first directories before PATH and caches hits', () async {
      final checks = <String>[];
      final existing = {'/opt/bin/tool', '/usr/bin/tool'};
      final probe = ProgramProbe(
        environment: const {'PATH': '/usr/local/bin:/usr/bin'},
        pathListSeparator: ':',
        exists: (path) async {
          checks.add(path);
          return existing.contains(path);
        },
      );

      expect(await probe.find('tool'), '/usr/bin/tool');
      expect(await probe.has('tool'), isTrue);
      // Cached: no extra stat calls.
      expect(checks, ['/usr/local/bin/tool', '/usr/bin/tool']);

      expect(
        await probe.find('tool', first: const ['/opt/bin']),
        '/opt/bin/tool',
      );
      expect(checks.last, '/opt/bin/tool');
    });

    test('caches misses until clearCache is called', () async {
      var calls = 0;
      final existing = <String>{};
      final probe = ProgramProbe(
        environment: const {'PATH': '/usr/bin'},
        pathListSeparator: ':',
        exists: (path) async {
          calls++;
          return existing.contains(path);
        },
      );

      expect(await probe.has('grim'), isFalse);
      expect(await probe.find('grim'), isNull);
      expect(calls, 1);

      existing.add('/usr/bin/grim');
      expect(await probe.has('grim'), isFalse);
      expect(calls, 1);

      probe.clearCache();
      expect(await probe.has('grim'), isTrue);
      expect(calls, 2);
    });

    test('returns null immediately for empty names or missing PATH', () async {
      var calls = 0;
      final probe = ProgramProbe(
        environment: const {},
        pathListSeparator: ':',
        exists: (_) async {
          calls++;
          return true;
        },
      );

      expect(await probe.find(''), isNull);
      expect(await probe.find('wpctl'), isNull);
      expect(calls, 0);
    });

    test('does not poison cache when exists throws', () async {
      var shouldThrow = true;
      final probe = ProgramProbe(
        environment: const {'PATH': '/usr/bin'},
        pathListSeparator: ':',
        exists: (_) async {
          if (shouldThrow) throw StateError('transient fs error');
          return true;
        },
      );

      await expectLater(probe.find('tool'), throwsStateError);
      shouldThrow = false;
      expect(await probe.find('tool'), '/usr/bin/tool');
    });

    test('supports custom pathListSeparator', () async {
      final probe = ProgramProbe(
        environment: const {'PATH': 'C:\\tools;C:\\bin'},
        pathListSeparator: ';',
        exists: (path) async => path.endsWith('tool'),
      );
      expect(await probe.has('tool'), isTrue);
    });
  });
}
