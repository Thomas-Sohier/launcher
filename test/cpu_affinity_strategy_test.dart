import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/cpu_affinity/cpu_affinity_strategy.dart';

void main() {
  const baseSpec = ApplicationLaunchSpec(
    executable: '/usr/bin/game',
    arguments: ['--fullscreen'],
    environment: {'FOO': 'bar'},
  );

  group('NoopCpuAffinityStrategy', () {
    test('returns spec unchanged', () {
      const strategy = NoopCpuAffinityStrategy();
      expect(strategy.apply(baseSpec, [0, 1, 2, 3]), same(baseSpec));
    });
  });

  group('WineCpuAffinityStrategy', () {
    const strategy = WineCpuAffinityStrategy();

    test('injects WINE_CPU_TOPOLOGY and preserves existing env vars', () {
      final result = strategy.apply(baseSpec, [0, 8, 1, 9]);
      expect(result.executable, baseSpec.executable);
      expect(result.arguments, baseSpec.arguments);
      expect(result.environment, {
        'FOO': 'bar',
        'WINE_CPU_TOPOLOGY': '4:0,8,1,9',
      });
    });

    test('returns spec unchanged when cpuIds is empty', () {
      expect(strategy.apply(baseSpec, const []), same(baseSpec));
    });
  });

  group('NativeCpuAffinityStrategy', () {
    test('prefers systemd-run when available', () {
      final strategy = NativeCpuAffinityStrategy(
        commandExists: (cmd) => cmd == 'systemd-run' || cmd == 'taskset',
      );
      final result = strategy.apply(baseSpec, [0, 1, 2, 3]);
      expect(result.executable, 'systemd-run');
      expect(result.arguments, [
        '--user',
        '--scope',
        '-p',
        'AllowedCPUs=0,1,2,3',
        '--',
        '/usr/bin/game',
        '--fullscreen',
      ]);
      expect(result.environment, baseSpec.environment);
    });

    test('falls back to taskset when systemd-run is unavailable', () {
      final strategy = NativeCpuAffinityStrategy(
        commandExists: (cmd) => cmd == 'taskset',
      );
      final result = strategy.apply(baseSpec, [0, 2, 4]);
      expect(result.executable, 'taskset');
      expect(result.arguments, [
        '-c',
        '0,2,4',
        '/usr/bin/game',
        '--fullscreen',
      ]);
    });

    test('returns spec unchanged when neither tool is available', () {
      final strategy = NativeCpuAffinityStrategy(commandExists: (_) => false);
      expect(strategy.apply(baseSpec, [0, 1]), same(baseSpec));
    });

    test('returns spec unchanged when cpuIds is empty', () {
      final strategy = NativeCpuAffinityStrategy(commandExists: (_) => true);
      expect(strategy.apply(baseSpec, const []), same(baseSpec));
    });
  });

  group('selectCpuAffinityStrategy', () {
    test('returns noop for Steam games', () {
      const steamSpec = ApplicationLaunchSpec(
        executable: 'steam',
        arguments: ['-silent', 'steam://rungameid/1234'],
        steamAppId: 1234,
      );
      expect(
        selectCpuAffinityStrategy(steamSpec),
        isA<NoopCpuAffinityStrategy>(),
      );
    });

    test('returns wine strategy for Wine/Proton/umu-run executables', () {
      for (final executable in [
        '/usr/bin/umu-run',
        'wine',
        '/opt/wine/bin/wine64',
        '/opt/proton/proton',
        '/opt/GE-Proton9-20/bin/proton-run',
      ]) {
        final spec = ApplicationLaunchSpec(executable: executable);
        expect(selectCpuAffinityStrategy(spec), isA<WineCpuAffinityStrategy>());
      }
    });

    test('returns wine strategy when matching exeRunner basename', () {
      const spec = ApplicationLaunchSpec(executable: '/usr/local/bin/myrunner');
      expect(
        selectCpuAffinityStrategy(spec, exeRunner: '/opt/tools/myrunner'),
        isA<WineCpuAffinityStrategy>(),
      );
    });

    test('returns wine strategy when WINEPREFIX or PROTONPATH is set', () {
      const winePrefixSpec = ApplicationLaunchSpec(
        executable: '/usr/bin/custom',
        environment: {'WINEPREFIX': '/tmp/prefix'},
      );
      const protonPathSpec = ApplicationLaunchSpec(
        executable: '/usr/bin/custom',
        environment: {'PROTONPATH': '/opt/proton'},
      );
      expect(
        selectCpuAffinityStrategy(winePrefixSpec),
        isA<WineCpuAffinityStrategy>(),
      );
      expect(
        selectCpuAffinityStrategy(protonPathSpec),
        isA<WineCpuAffinityStrategy>(),
      );
    });

    test('returns native strategy otherwise', () {
      expect(
        selectCpuAffinityStrategy(baseSpec, commandExists: (_) => false),
        isA<NativeCpuAffinityStrategy>(),
      );
    });

    test('selectCpuAffinityStrategyAsync uses ProgramProbe', () async {
      final probe = ProgramProbe(
        environment: const {'PATH': '/usr/bin'},
        exists: (path) async => path.endsWith('taskset'),
      );
      final strategy = await selectCpuAffinityStrategyAsync(
        baseSpec,
        probe: probe,
      );
      expect(strategy, isA<NativeCpuAffinityStrategy>());
      expect(strategy.apply(baseSpec, [0, 1]).executable, 'taskset');
    });
  });
}
