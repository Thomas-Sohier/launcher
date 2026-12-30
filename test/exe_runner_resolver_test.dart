import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/games/application/exe_runner_resolver.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';

void main() {
  group('ResolvedExeRunner', () {
    test('equality, hashCode, command and isAutomatic', () {
      const manualA = ManualExeRunner('wine');
      const manualB = ManualExeRunner('wine');
      const manualOther = ManualExeRunner('umu-run');
      const autoUmuA = AutoExeRunner('umu-run');
      const autoUmuB = AutoExeRunner('umu-run');
      const autoWine = AutoExeRunner('wine');
      const noneA = NoExeRunner();
      const noneB = NoExeRunner();

      expect(manualA, manualB);
      expect(manualA.hashCode, manualB.hashCode);
      expect(manualA, isNot(manualOther));
      expect(manualA, isNot(autoWine));

      expect(autoUmuA, autoUmuB);
      expect(autoUmuA.hashCode, autoUmuB.hashCode);
      expect(autoUmuA, isNot(autoWine));
      expect(autoUmuA, isNot(manualOther));

      expect(noneA, noneB);
      expect(noneA.hashCode, noneB.hashCode);
      expect(noneA, isNot(manualA));
      expect(noneA, isNot(autoUmuA));

      expect(manualA.command, 'wine');
      expect(manualA.isAutomatic, isFalse);

      expect(autoUmuA.command, 'umu-run');
      expect(autoUmuA.isAutomatic, isTrue);

      expect(noneA.command, '');
      expect(noneA.isAutomatic, isTrue);
    });
  });

  group('resolveExeRunner', () {
    const env = {'PATH': '/usr/local/bin:/usr/bin'};

    test('manual runner wins over PATH even when umu-run is present', () async {
      var probed = false;
      final resolved = await resolveExeRunner(
        configured: '  wine  ',
        environment: env,
        exists: (path) async {
          probed = true;
          return path == '/usr/bin/umu-run';
        },
      );

      expect(resolved, const ManualExeRunner('wine'));
      expect(resolved.command, 'wine');
      expect(resolved.isAutomatic, isFalse);
      expect(probed, isFalse);
    });

    test(
      'empty configured prefers umu-run when both umu-run and wine exist',
      () async {
        final existing = {'/usr/bin/umu-run', '/usr/local/bin/wine'};
        final resolved = await resolveExeRunner(
          configured: '',
          environment: env,
          exists: (path) async => existing.contains(path),
        );

        expect(resolved, const AutoExeRunner('umu-run'));
        expect(resolved.command, 'umu-run');
        expect(resolved.isAutomatic, isTrue);
      },
    );

    test('falls back to wine when only wine exists', () async {
      final existing = {'/usr/bin/wine'};
      final resolved = await resolveExeRunner(
        configured: '   ',
        environment: env,
        exists: (path) async => existing.contains(path),
      );

      expect(resolved, const AutoExeRunner('wine'));
      expect(resolved.command, 'wine');
      expect(resolved.isAutomatic, isTrue);
    });

    test('returns NoExeRunner when neither umu-run nor wine exists', () async {
      final resolved = await resolveExeRunner(
        configured: '',
        environment: env,
        exists: (_) async => false,
      );

      expect(resolved, const NoExeRunner());
      expect(resolved.command, '');
      expect(resolved.isAutomatic, isTrue);
    });
  });

  group('exeRunner providers', () {
    test('effectiveExeRunnerProvider reflects auto-detected runner', () async {
      final previous = resolvePlatformExeRunner;
      addTearDown(() => resolvePlatformExeRunner = previous);
      resolvePlatformExeRunner = (configured) async => configured.trim().isEmpty
          ? const AutoExeRunner('umu-run')
          : ManualExeRunner(configured.trim());

      final container = ProviderContainer(
        overrides: [settingsProvider.overrideWithValue(const Settings())],
      );
      addTearDown(container.dispose);

      final resolved = await container.read(resolvedExeRunnerProvider.future);
      expect(resolved, const AutoExeRunner('umu-run'));
      expect(container.read(effectiveExeRunnerProvider), 'umu-run');
    });

    test('effectiveExeRunnerProvider returns empty for NoExeRunner', () async {
      final container = ProviderContainer(
        overrides: [settingsProvider.overrideWithValue(const Settings())],
      );
      addTearDown(container.dispose);

      final resolved = await container.read(resolvedExeRunnerProvider.future);
      expect(resolved, const NoExeRunner());
      expect(container.read(effectiveExeRunnerProvider), '');
    });
  });
}
