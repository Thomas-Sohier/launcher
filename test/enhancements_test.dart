import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_session.dart';
import 'package:switch_launcher/src/features/enhancements/application/linux_fsr4.dart';
import 'package:switch_launcher/src/features/enhancements/application/linux_mako.dart';
import 'package:switch_launcher/src/features/enhancements/application/linux_optiscaler.dart';
import 'package:switch_launcher/src/features/enhancements/application/linux_programs.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/features/enhancements/models/fsr4.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:toml/toml.dart';

const _umu = ApplicationLaunchSpec(
  executable: 'umu-run',
  arguments: ['/games/Prey.exe'],
  cwd: '/games',
  environment: {'GAMEID': 'umu-default'},
  processTree: true,
);

const _steam = ApplicationLaunchSpec(
  executable: 'steam',
  arguments: ['-silent', 'steam://rungameid/480490'],
  steamAppId: 480490,
);

CatalogApplication _game({
  ApplicationLaunchSpec spec = _umu,
  CatalogSourceKind kind = CatalogSourceKind.pcGame,
}) => CatalogApplicationAdapter(
  namespace: 'local',
  sourceId: 'prey',
  title: 'Prey',
  source: CatalogSource(kind: kind),
  launchSpec: spec,
);

LinuxFsr4 _fsr4({
  String runner = 'umu-run',
  Map<String, String> environment = const {},
  Set<String> files = const {'/usr/bin/umu-run'},
  String? steamTool = 'GE-Proton10-25',
}) => LinuxFsr4(
  windowsRunner: () => runner,
  environment: {'PATH': '/usr/bin', ...environment},
  exists: (path) async => files.contains(path),
  steamCompatTool: (_) async => steamTool,
);

void main() {
  group('catalogue', () {
    test('keys are unique, initial choices exist, texts are translated', () {
      const french = AppStrings('fr');
      final keys = <String>{};
      void translated(String text) => expect(
        french.text(text),
        isNot(text),
        reason: 'missing in lib/src/i18n/strings.dart',
      );
      for (final system in kEnhancements) {
        [...system.help, system.requirement].forEach(translated);
        for (final option in system.options) {
          expect(keys.add(option.key), isTrue, reason: option.key);
          expect(option.choice(option.initial).id, option.initial);
          expect(enhancementOf(option), system);
          if (option.requirement != null) {
            expect(kEnhancements.map((s) => s.id), isNot(contains(option.key)));
          }

          [
            option.label,
            option.description,
            ...option.help,
            ?option.requirement,
          ].forEach(translated);
        }
      }
      for (final key in Settings.defaultQuickPins) {
        expect(enhancementOption(key), isNotNull, reason: key);
      }
    });

    test('statuses are translated', () {
      for (final status in EnhancementStatus.values) {
        expect(const AppStrings('fr').text(status.label), isNot(status.label));
      }
    });

    test('an unknown stored value reads as the initial one', () {
      const values = EnhancementValues({'mako_output': '75', 'fsr4': 'on'});
      expect(values[makoOutput], 'x2');
      expect(values.isOn(fsr4Upgrade), isTrue);
      expect(values.applies(makoOutput), isFalse);
      expect(values.applies(fsr4Indicator), isTrue);
    });

    test('a step wraps at both ends', () {
      expect(
        const EnhancementValues({'mako_output': 'x4'}).step(makoOutput, 1),
        'off',
      );
      expect(
        const EnhancementValues({'mako_output': 'off'}).step(makoOutput, -1),
        'x4',
      );
    });
  });

  group('configuration', () {
    Settings load(String toml) =>
        LauncherConfig.fromMap(TomlDocument.parse(toml).toMap()).settings;

    test('the former fsr4_upgrade is kept', () {
      expect(load('[settings]\nfsr4_upgrade = true').enhancements, {
        'fsr4': 'on',
      });
      expect(load('[settings]\nfsr4_upgrade = false').enhancements, isEmpty);
    });

    test('booleans and numbers written by hand are understood', () {
      final values = EnhancementValues(
        load(
          '[settings]\nquick_pins = []\n'
          '[settings.enhancements]\nmako = true\nmako_output = 120',
        ).enhancements,
      );
      expect(values.isOn(makoLoad), isTrue);
      expect(values[makoOutput], '120');
    });

    test('a game profile overrides one choice and survives its file', () {
      final profile = const GamePerfProfile(
        enabled: false,
        fpsLimit: 60,
      ).withEnhancement('mako_output', '60');
      expect(profile.enabled, isFalse);
      expect(profile.fpsLimit, 60);
      expect(GamePerfProfile.fromJson(profile.toJson()), profile);
      expect(profile, isNot(const GamePerfProfile(enabled: false)));
      final values = const EnhancementValues({
        'mako': 'on',
        'mako_output': 'x3',
      }).under(profile.enhancements);
      expect(values.isOn(makoLoad), isTrue);
      expect(values[makoOutput], '60');
    });
  });

  group('FSR 4', () {
    test('sets the variables GE-Proton reads, for umu-run only', () async {
      const on = EnhancementValues({'fsr4': 'on', 'fsr4_indicator': 'on'});
      expect((await _fsr4().prepare(_umu, on)).environment, {
        'GAMEID': 'umu-default',
        'PROTON_FSR4_UPGRADE': '1',
        'PROTON_FSR4_INDICATOR': '1',
      });
      const native = ApplicationLaunchSpec(executable: '/games/start.sh');
      expect(await _fsr4().obstacle(native, on), 'Only for Windows games');
      expect(await _fsr4().obstacle(_umu, on), isNull);
      expect(await _fsr4().prepare(_umu, const EnhancementValues()), _umu);
    });

    test('a library chosen for the session wins', () async {
      final spec = await _fsr4(
        environment: {'PROTON_FSR4_UPGRADE': '/fsr4.dll'},
      ).prepare(_umu, const EnhancementValues({'fsr4': 'on'}));
      expect(spec.environment.keys, ['GAMEID']);
    });

    test('a Steam game needs GE-Proton', () async {
      const on = EnhancementValues({'fsr4': 'on', 'fsr4_steam': 'on'});
      for (final tool in ['GE-Proton10-25', 'Proton-GE Latest']) {
        expect(await _fsr4(steamTool: tool).obstacle(_steam, on), isNull);
      }
      for (final tool in ['proton_experimental', null]) {
        expect(
          await _fsr4(steamTool: tool).obstacle(_steam, on),
          contains('GE-Proton'),
        );
      }
    });

    test('needs umu-run', () async {
      const detected = EnhancementStatus.detected;
      expect(await _fsr4().status(), detected);
      expect(await _fsr4(runner: '/usr/bin/umu-run').status(), detected);
      expect(await _fsr4(runner: 'wine').status(), EnhancementStatus.notSetUp);
      expect(await _fsr4(runner: '').status(), EnhancementStatus.notSetUp);
      for (final runner in ['umu-run', '/opt/umu-run', 'wine', '']) {
        expect(
          await _fsr4(runner: runner, files: const {}).status(),
          EnhancementStatus.notInstalled,
        );
      }
    });
  });

  group('MAKO', () {
    late Map<String, String> written;
    LinuxMako port({Set<String> files = const {'/h/.local/bin/mako-launch'}}) =>
        LinuxMako(
          environment: {'HOME': '/h', 'PATH': '/usr/bin:/opt/bin'},
          exists: (path) async => files.contains(path),
          write: (path, content) async => written[path] = content,
        );
    setUp(() => written = {});

    test('wraps the command and points it at our own profile', () async {
      const on = EnhancementValues({'mako': 'on'});
      final spec = await port().prepare(_umu, on);
      expect(spec.executable, '/h/.local/bin/mako-launch');
      expect(spec.arguments, ['--', 'umu-run', '/games/Prey.exe']);
      expect(spec.cwd, '/games');
      expect(spec.processTree, isTrue);
      const path = '/h/.local/state/switch-launcher/mako/mako.toml';
      expect(spec.environment, {
        'GAMEID': 'umu-default',
        'MAKO_CONFIG': path,
        'MAKO_PROFILE': 'switch-launcher',
      });
      expect(written.keys, [path]);
    });

    test('off, or not installed: the game is left alone', () async {
      expect(await port().prepare(_umu, const EnhancementValues()), _umu);
      final missing = port(files: const {});
      expect(await missing.status(), EnhancementStatus.notInstalled);
      expect(
        await missing.prepare(_umu, const EnhancementValues({'mako': 'on'})),
        _umu,
      );
      expect(written, isEmpty);
      expect(
        await port(files: {'/opt/bin/mako-launch'}).status(),
        EnhancementStatus.detected,
      );
    });

    group('Flatpak', () {
      late Directory root;
      const on = EnhancementValues({'mako': 'on', 'mako_flatpak': 'on'});
      const game = ApplicationLaunchSpec(
        executable: 'flatpak',
        arguments: ['run', 'org.ryujinx.Ryujinx', '/roms/a b.nsp'],
      );

      setUp(() async {
        root = await Directory.systemTemp.createTemp('flatpak');
        addTearDown(() => root.delete(recursive: true));
      });

      void deploy(String ref, String metadata) =>
          File('${root.path}/$ref/active/metadata')
            ..createSync(recursive: true)
            ..writeAsStringSync(metadata);
      void extension(String version) => deploy(
        'runtime/org.freedesktop.Platform.VulkanLayer.makorender/'
            'x86_64/$version',
        '',
      );
      void app(String runtime) => deploy(
        'app/org.ryujinx.Ryujinx/current',
        '[Application]\nname=org.ryujinx.Ryujinx\nruntime=$runtime\n',
      );
      LinuxMako mako() => LinuxMako(
        environment: {'HOME': '/h'},
        exists: (_) async => true,
        write: (path, content) async => written[path] = content,
        flatpak: FlatpakInstallations([root.path]),
      );

      test('says what is missing', () async {
        app('org.freedesktop.Platform/x86_64/24.08');
        expect(
          await mako().obstacle(game, const EnhancementValues({'mako': 'on'})),
          contains('Off'),
        );
        expect(await mako().statusOf(makoOutput), EnhancementStatus.detected);
        expect(
          await mako().statusOf(makoFlatpak),
          EnhancementStatus.notInstalled,
        );
        expect(await mako().obstacle(game, on), contains('not installed'));
        extension('25.08');
        expect(await mako().statusOf(makoFlatpak), EnhancementStatus.detected);
        expect(await mako().obstacle(game, on), contains('another version'));
        extension('24.08');
        expect(await mako().obstacle(game, on), isNull);
        expect(await mako().obstacle(_umu, on), isNull);
      });

      test('a KDE or GNOME runtime names the versions it loads', () async {
        app('org.kde.Platform/x86_64/6.8');
        deploy(
          'runtime/org.kde.Platform/x86_64/6.8',
          '[Runtime]\nname=org.kde.Platform\n\n'
              '[Extension org.freedesktop.Platform.GL]\nversion=1.4\n\n'
              '[Extension org.freedesktop.Platform.VulkanLayer]\n'
              'versions=24.08;1.4\n',
        );
        extension('1.4');
        expect(await mako().obstacle(game, on), isNull);
      });

      test('goes in through options of this launch only', () async {
        final spec = await mako().prepare(game, on);
        expect(spec.executable, 'flatpak');
        expect(spec.environment, isEmpty);
        expect(spec.arguments.first, 'run');
        expect(spec.arguments.skip(spec.arguments.length - 2), [
          'org.ryujinx.Ryujinx',
          '/roms/a b.nsp',
        ]);
        const dir = '/h/.local/state/switch-launcher/mako';
        expect(
          spec.arguments,
          containsAll([
            '--filesystem=$dir:rw',
            '--env=MAKO_CONFIG=$dir/mako.toml',
            '--env=MAKO_PROFILE=switch-launcher',
            '--env=ENABLE_MAKO=1',
            '--env=DISABLE_GAMESCOPE_WSI=1',
            '--unset-env=VK_ADD_IMPLICIT_LAYER_PATH',
          ]),
        );
        expect(
          spec.arguments.sublist(1, spec.arguments.length - 2),
          everyElement(startsWith('--')),
        );
        expect(written.keys, ['$dir/mako.toml']);
      });
    });

    Map<String, dynamic> profile(Map<String, String> values) {
      final toml = TomlDocument.parse(
        LinuxMako.config(EnhancementValues({'mako': 'on', ...values})),
      ).toMap();
      expect(toml['version'], 2);
      return (toml['profile'] as List).single as Map<String, dynamic>;
    }

    test('a target is adaptive, a multiplier is fixed', () {
      expect(
        profile({'mako_output': '120'}),
        allOf(
          containsPair('adaptive', true),
          containsPair('target_fps', 120),
          containsPair('adaptive_target_refresh_rate', false),
          containsPair('frame_generation_enabled', true),
        ),
      );
      expect(
        profile({'mako_output': 'screen'}),
        allOf(
          containsPair('adaptive', true),
          containsPair('adaptive_target_refresh_rate', true),
        ),
      );
      expect(
        profile({'mako_output': 'x3', 'mako_quality': 'performance'}),
        allOf(
          containsPair('adaptive', false),
          containsPair('multiplier', 3),
          containsPair('mako_fg_mode', 'performance'),
        ),
      );
    });

    test('off pauses it but keeps room to resume', () {
      for (final values in [
        {'mako_output': 'off'},
        {'mako': 'off'},
      ]) {
        expect(
          profile(values),
          allOf(
            containsPair('frame_generation_enabled', false),
            containsPair('frame_generation_provisioned', true),
          ),
        );
      }
    });

    test('replaces its file, and says when it cannot', () async {
      final dir = await Directory.systemTemp.createTemp('mako');
      addTearDown(() => dir.delete(recursive: true));
      final real = LinuxMako(environment: {'XDG_STATE_HOME': dir.path});
      await real.update(const EnhancementValues({'mako': 'on'}));
      await real.update(
        const EnhancementValues({'mako': 'on', 'mako_output': '60'}),
      );
      final file = File(real.configPath);
      expect(await file.readAsString(), contains('target_fps = 60'));
      expect(file.parent.listSync(), hasLength(1));

      final broken = LinuxMako(
        environment: const {},
        write: (_, _) async => throw const FileSystemException('full'),
      );
      expect(
        broken.update(const EnhancementValues()),
        throwsA(isA<EnhancementException>()),
      );
    });
  });

  group('session', () {
    late EnhancementValues values;
    late List<String> written;
    late List<String> failures;
    var broken = false;

    EnhancementSession session() => EnhancementSession(
      ports: [
        _fsr4(),
        LinuxMako(
          environment: {'HOME': '/h'},
          exists: (_) async => true,
          write: (_, content) async => broken
              ? throw const FileSystemException('full')
              : written.add(content),
        ),
      ],
      values: (_) async => values,
      onFailed: (system, _) => failures.add(system.id),
    );

    setUp(() {
      values = const EnhancementValues({'fsr4': 'on', 'mako': 'on'});
      written = [];
      failures = [];
      broken = false;
    });

    test('combines the systems, the wrapper last', () async {
      final s = session();
      final started = await s.prepare(_game());
      expect(started.id, 'local:prey');
      expect(started.launchSpec.arguments.first, '--');
      expect(started.launchSpec.environment['PROTON_FSR4_UPGRADE'], '1');
      expect(s.isLoaded(mako, 'local:prey'), isTrue);
      expect(s.isLoaded(mako, 'local:other'), isFalse);
      expect(await s.obstacle(makoOutput, 'local:prey', values), isNull);
      expect(await s.obstacle(makoOutput, 'local:other', values), isNull);

      values = values.under({'mako_output': '90'});
      await s.refresh();
      expect(written.last, contains('target_fps = 90'));
    });

    test('desktop software is left alone', () async {
      final game = _game(kind: CatalogSourceKind.desktop);
      final s = session();
      expect(await s.prepare(game), same(game));
      expect(await s.obstacle(makoOutput, game.id, values), isNotNull);
      expect(s.isLoaded(mako, game.id), isFalse);
      expect(written, isEmpty);
    });

    test(
      'manual Linux utility is left alone; manual Windows target gets enhancements',
      () async {
        final s = session();
        final utility = _game(
          kind: CatalogSourceKind.manual,
          spec: const ApplicationLaunchSpec(executable: '/usr/bin/kodi'),
        );
        expect(await s.prepare(utility), same(utility));
        expect(
          await s.obstacle(makoOutput, utility.id, values),
          'Not for this application',
        );
        expect(s.isLoaded(mako, utility.id), isFalse);

        final winManual = _game(
          kind: CatalogSourceKind.manual,
          spec: const ApplicationLaunchSpec(
            executable: 'umu-run',
            arguments: ['--flag', '/games/Prey.exe'],
            cwd: '/games',
          ),
        );
        final started = await s.prepare(winManual);
        expect(s.isLoaded(mako, started.id), isTrue);
        expect(started.launchSpec.environment['PROTON_FSR4_UPGRADE'], '1');
      },
    );

    test('a Steam game: off by default, then through a wrapper', () async {
      final game = _game(kind: CatalogSourceKind.steam, spec: _steam);
      final s = session();
      expect(await s.prepare(game), same(game));
      expect(
        await s.obstacle(makoOutput, game.id, values),
        'Off for Steam games',
      );
      // Its own switch stays usable.
      expect(await s.obstacle(makoSteam, game.id, values), isNull);

      values = values.under({'mako_steam': 'on', 'fsr4_steam': 'on'});
      final spec = (await s.prepare(game)).launchSpec;
      expect(spec.executable, 'steam');
      expect(spec.arguments, _steam.arguments);
      expect(spec.wrapper, ['/h/.local/bin/mako-launch', '--']);
      expect(spec.environment, {
        'PROTON_FSR4_UPGRADE': '1',
        'MAKO_CONFIG': '/h/.local/state/switch-launcher/mako/mako.toml',
        'MAKO_PROFILE': 'switch-launcher',
      });

      // Steam did not take them: nothing is loaded, and it is said once.
      s.leftOut(StoreOptionsIssue.storeRunning);
      expect(s.isLoaded(mako, game.id), isFalse);
      expect(failures, hasLength(1));
      s.leftOut(StoreOptionsIssue.ignored);
      expect(failures, hasLength(1));
    });

    test('an emulator of the machine receives MAKO, not FSR 4', () async {
      final s = session();
      final started = await s.prepare(
        _game(
          kind: CatalogSourceKind.emulation,
          spec: const ApplicationLaunchSpec(
            executable: '/h/Applications/publish/Ryujinx.sh',
            arguments: ['/roms/a.nsp'],
          ),
        ),
      );
      expect(started.launchSpec.arguments, [
        '--',
        '/h/Applications/publish/Ryujinx.sh',
        '/roms/a.nsp',
      ]);
      expect(
        started.launchSpec.environment.keys,
        isNot(contains('PROTON_FSR4_UPGRADE')),
      );
      expect(await s.obstacle(fsr4Upgrade, started.id, values), isNotNull);
      expect(await s.obstacle(makoOutput, started.id, values), isNull);
    });

    test('Flatpak: off says so, its own switch stays usable', () async {
      final s = session();
      final game = _game(
        kind: CatalogSourceKind.flatpak,
        spec: const ApplicationLaunchSpec(
          executable: 'flatpak',
          arguments: ['run', 'org.example.Game'],
        ),
      );
      expect(await s.prepare(game), same(game));
      expect(
        await s.obstacle(makoOutput, game.id, values),
        'Off for Flatpak applications',
      );
      expect(
        await s.obstacle(makoFlatpak, game.id, values),
        isNot('Off for Flatpak applications'),
      );
    });

    test('a system that fails is reported, the game still starts', () async {
      broken = true;
      final s = session();
      final started = await s.prepare(_game());
      expect(started.launchSpec.executable, 'umu-run');
      expect(started.launchSpec.environment['PROTON_FSR4_UPGRADE'], '1');
      expect(failures, ['mako']);
      expect(s.isLoaded(mako, 'local:prey'), isFalse);
    });

    test('nothing is written for a game started without the system', () async {
      values = const EnhancementValues();
      final s = session();
      final game = _game();
      expect(await s.prepare(game), same(game));
      expect(await s.obstacle(makoLoad, game.id, values), isNull);

      values = const EnhancementValues({'mako': 'on'});
      await s.refresh();
      expect(written, isEmpty);
    });

    test('clear forgets the session so refresh is a no-op', () async {
      final s = session();
      await s.prepare(_game());
      expect(s.isLoaded(mako, 'local:prey'), isTrue);

      s.clear();
      expect(s.isLoaded(mako, 'local:prey'), isFalse);
      written.clear();
      await s.refresh();
      expect(written, isEmpty);
    });

    test('file-based port (OptiScaler) is tracked in isLoaded even when spec '
        'is unchanged', () async {
      String? writtenIni;
      final s = EnhancementSession(
        ports: [
          LinuxOptiscaler(
            exists: (path) async => path == '/games/OptiScaler.ini',
            read: (_) async => '[Upscalers]\nDx11Upscaler=auto\n',
            write: (_, content) async => writtenIni = content,
          ),
        ],
        values: (_) async =>
            const EnhancementValues({'optiscaler_upscaler': 'fsr31'}),
        onFailed: (system, _) => failures.add(system.id),
      );
      final game = _game();
      final prepared = await s.prepare(game);
      expect(prepared, same(game));
      expect(s.isLoaded(optiscaler, game.id), isTrue);
      expect(writtenIni, contains('Dx11Upscaler=fsr31'));
      expect(failures, isEmpty);
    });
  });
}
