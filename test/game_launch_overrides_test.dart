import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';

CatalogApplication _game(String id, ApplicationLaunchSpec spec) =>
    CatalogApplicationAdapter(
      namespace: 'local',
      sourceId: id,
      source: const CatalogSource(kind: CatalogSourceKind.manual),
      title: id,
      launchSpec: spec,
    );

void main() {
  group('env validation and parsing', () {
    test('isValidEnvKey accepts POSIX names only', () {
      expect(isValidEnvKey('MANGOHUD'), isTrue);
      expect(isValidEnvKey('_PRIVATE_1'), isTrue);
      expect(isValidEnvKey('a1_B2'), isTrue);
      expect(isValidEnvKey(''), isFalse);
      expect(isValidEnvKey('1BAD'), isFalse);
      expect(isValidEnvKey('BAD-KEY'), isFalse);
      expect(isValidEnvKey('BAD.KEY'), isFalse);
      expect(isValidEnvKey('BAD=KEY'), isFalse);
    });

    test(
      'parseEnvAssignments handles lines, spaces, quotes, comments and bad keys',
      () {
        final parsed = parseEnvAssignments('''
# Comment line
MANGOHUD=1 PROTON_ENABLE_NVAPI=1
DXVK_CONFIG="dxvk.hud = fps"
PATH_EXTRA='/opt/foo bar'
EQUAL_VALUE=a=b=c
1INVALID=drop
no_equals_token
=no_key
''');
        expect(parsed, {
          'MANGOHUD': '1',
          'PROTON_ENABLE_NVAPI': '1',
          'DXVK_CONFIG': 'dxvk.hud = fps',
          'PATH_EXTRA': '/opt/foo bar',
          'EQUAL_VALUE': 'a=b=c',
        });
      },
    );
  });

  group('GamePerfProfile launch overrides JSON', () {
    test('omits customRunner and customEnv when empty or whitespace', () {
      final json = const GamePerfProfile(customRunner: '   ').toJson();
      expect(json.containsKey('customRunner'), isFalse);
      expect(json.containsKey('customEnv'), isFalse);
    });

    test('round-trips customRunner and valid customEnv', () {
      const profile = GamePerfProfile(
        fpsLimit: 60,
        customRunner: '  umu-run  ',
        customEnv: {'MANGOHUD': '1', '1BAD': 'ignored', 'PROTON_LOG': '1'},
      );
      final json = profile.toJson();
      expect(json['customRunner'], 'umu-run');
      expect(json['customEnv'], {'MANGOHUD': '1', 'PROTON_LOG': '1'});

      final decoded = GamePerfProfile.fromJson(json);
      expect(decoded.customRunner, 'umu-run');
      expect(decoded.customEnv, {'MANGOHUD': '1', 'PROTON_LOG': '1'});
      expect(decoded, profile);
      expect(decoded.hasLaunchOverrides, isTrue);
    });

    test('fromJson drops invalid env keys and non-string values', () {
      final decoded = GamePerfProfile.fromJson(const {
        'customRunner': '',
        'customEnv': {'GOOD': 'yes', 'BAD-KEY': 'no', 'NUM': 42},
      });
      expect(decoded.customRunner, isNull);
      expect(decoded.customEnv, {'GOOD': 'yes'});
      expect(decoded.hasLaunchOverrides, isTrue);
    });

    test('over merges customEnv and prefers child customRunner', () {
      const base = GamePerfProfile(
        customRunner: 'wine',
        customEnv: {'A': '1', 'B': '2'},
      );
      const child = GamePerfProfile(
        customRunner: 'umu-run',
        customEnv: {'B': 'override', 'C': '3'},
      );
      final merged = child.over(base);
      expect(merged.customRunner, 'umu-run');
      expect(merged.customEnv, {'A': '1', 'B': 'override', 'C': '3'});
    });
  });

  group('applyLaunchConfig launch overrides', () {
    final topology = buildTopologyFromSiblings(['0,1']);

    test(
      'merges valid customEnv and wraps spec when customRunner exists',
      () async {
        final game = _game(
          'test:game',
          const ApplicationLaunchSpec(
            executable: '/games/App',
            arguments: ['--fullscreen'],
            environment: {'BASE': '1', 'OVERRIDE': 'old'},
          ),
        );
        final prepared = await applyLaunchConfig(
          game,
          prepareEnhancements: (app) async => app,
          config: const GamePerfProfile(
            customRunner: 'umu-run',
            customEnv: {
              'OVERRIDE': 'new',
              'MANGOHUD': '1',
              'BAD-KEY': 'dropped',
            },
          ),
          readCpuTopology: () async => topology,
          exeRunner: '',
          commandExists: (cmd) => cmd == 'umu-run',
        );

        expect(prepared.launchSpec.executable, 'umu-run');
        expect(prepared.launchSpec.arguments, ['/games/App', '--fullscreen']);
        expect(prepared.launchSpec.environment, {
          'BASE': '1',
          'OVERRIDE': 'new',
          'MANGOHUD': '1',
        });
      },
    );

    test(
      'falls back to original command when customRunner is missing',
      () async {
        final game = _game(
          'test:game',
          const ApplicationLaunchSpec(
            executable: '/games/App',
            arguments: ['--windowed'],
          ),
        );
        final prepared = await applyLaunchConfig(
          game,
          prepareEnhancements: (app) async => app,
          config: const GamePerfProfile(
            customRunner: 'missing-runner',
            customEnv: {'MANGOHUD': '1'},
          ),
          readCpuTopology: () async => topology,
          exeRunner: '',
          commandExists: (_) => false,
        );

        expect(prepared.launchSpec.executable, '/games/App');
        expect(prepared.launchSpec.arguments, ['--windowed']);
        expect(prepared.launchSpec.environment, {'MANGOHUD': '1'});
      },
    );

    test(
      'supports absolute path customRunner check when commandExists omitted',
      () async {
        final tmp = Directory.systemTemp.createTempSync('runner_override_test');
        addTearDown(() => tmp.deleteSync(recursive: true));
        final runner = File('${tmp.path}/fake-runner')..writeAsStringSync('');

        final game = _game(
          'test:game',
          const ApplicationLaunchSpec(executable: '/games/App'),
        );
        final prepared = await applyLaunchConfig(
          game,
          prepareEnhancements: (app) async => app,
          config: GamePerfProfile(customRunner: runner.path),
          readCpuTopology: () async => topology,
          exeRunner: '',
        );

        expect(prepared.launchSpec.executable, runner.path);
        expect(prepared.launchSpec.arguments, ['/games/App']);
      },
    );

    test(
      'forceX11ForGamescope injects X11 env and Flatpak --nosocket=wayland',
      () async {
        final app = _game(
          'flatpak:com.edde746.plezy',
          const ApplicationLaunchSpec(
            executable: 'flatpak',
            arguments: ['run', 'com.edde746.plezy'],
          ),
        );
        final prepared = await applyLaunchConfig(
          app,
          prepareEnhancements: (a) async => a,
          config: const GamePerfProfile(),
          readCpuTopology: () async => topology,
          exeRunner: '',
          forceX11ForGamescope: true,
        );

        expect(prepared.launchSpec.environment['WAYLAND_DISPLAY'], '');
        expect(prepared.launchSpec.environment['GDK_BACKEND'], 'x11');
        expect(prepared.launchSpec.environment['QT_QPA_PLATFORM'], 'xcb');
        expect(prepared.launchSpec.environment['SDL_VIDEODRIVER'], 'x11');
        expect(prepared.launchSpec.environment['GTK_IM_MODULE'], 'ibus');
        expect(prepared.launchSpec.environment['QT_IM_MODULE'], 'ibus');
        expect(
          prepared.launchSpec.arguments,
          containsAllInOrder([
            'run',
            '--nosocket=wayland',
            '--env=GDK_BACKEND=x11',
            '--env=QT_QPA_PLATFORM=xcb',
            '--env=SDL_VIDEODRIVER=x11',
            '--env=ELECTRON_OZONE_PLATFORM_HINT=x11',
            '--env=GTK_IM_MODULE=ibus',
            '--env=QT_IM_MODULE=ibus',
            'com.edde746.plezy',
          ]),
        );
      },
    );

    test('customEnv overrides gamescope X11 defaults', () async {
      final app = _game(
        'local:app',
        const ApplicationLaunchSpec(executable: '/usr/bin/app'),
      );
      final prepared = await applyLaunchConfig(
        app,
        prepareEnhancements: (a) async => a,
        config: const GamePerfProfile(customEnv: {'GDK_BACKEND': 'wayland'}),
        readCpuTopology: () async => topology,
        exeRunner: '',
        forceX11ForGamescope: true,
      );

      expect(prepared.launchSpec.environment['GDK_BACKEND'], 'wayland');
      expect(prepared.launchSpec.environment['QT_QPA_PLATFORM'], 'xcb');
    });
  });
}
