import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';

class _Config extends ConfigNotifier {
  _Config(this.initial);

  final Settings initial;

  @override
  Future<LauncherConfig> build() async =>
      LauncherConfig(settings: initial, sections: const []);
}

void main() {
  group('GamePerfProfile inheritance & cpuAffinityCores', () {
    test(
      'override.over(global) inherits null fields and merges enhancements',
      () {
        const global = GamePerfProfile(
          fpsLimit: 60,
          tdpWatts: 15,
          scalingFilter: ScalingFilter.fsr,
          cpuAffinityCores: 4,
          enhancements: {'mako': 'on', 'mako_output': 'x2'},
        );
        const override = GamePerfProfile(
          fpsLimit: 40,
          enhancements: {'mako_output': 'x3'},
        );

        final resolved = override.over(global);
        expect(resolved.fpsLimit, 40);
        expect(resolved.tdpWatts, 15);
        expect(resolved.scalingFilter, ScalingFilter.fsr);
        expect(resolved.cpuAffinityCores, 4);
        expect(resolved.enhancements, {'mako': 'on', 'mako_output': 'x3'});
      },
    );

    test('cpuAffinityCores: null inherits, 0 overrides to all cores, '
        'positive overrides', () {
      const global = GamePerfProfile(cpuAffinityCores: 4);

      expect(GamePerfProfile.empty.over(global).cpuAffinityCores, 4);
      expect(
        const GamePerfProfile(
          cpuAffinityCores: 0,
        ).over(global).cpuAffinityCores,
        0,
      );
      expect(
        const GamePerfProfile(
          cpuAffinityCores: 6,
        ).over(global).cpuAffinityCores,
        6,
      );
    });

    test('withoutField resets only the specified field', () {
      const profile = GamePerfProfile(
        fpsLimit: 30,
        tdpWatts: 12,
        cpuAffinityCores: 4,
        enhancements: {'mako': 'on'},
      );
      final updated = profile.withoutField(PerfField.cpuAffinityCores);
      expect(updated.cpuAffinityCores, isNull);
      expect(updated.fpsLimit, 30);
      expect(updated.tdpWatts, 12);
      expect(updated.enhancements, {'mako': 'on'});
    });

    test('withoutEnhancement removes only the specified enhancement key', () {
      const profile = GamePerfProfile(
        fpsLimit: 45,
        enhancements: {'mako': 'on', 'mako_output': 'x3'},
      );
      final updated = profile.withoutEnhancement('mako_output');
      expect(updated.fpsLimit, 45);
      expect(updated.enhancements, {'mako': 'on'});
      expect(() => updated.enhancements['x'] = 'y', throwsUnsupportedError);
    });
  });

  group('PerfProfiles unified helpers', () {
    test('resolveConfigForGame delegates to effectiveFor', () {
      const profiles = PerfProfiles(
        global: GamePerfProfile(fpsLimit: 60, cpuAffinityCores: 4),
        apps: {'game:1': GamePerfProfile(tdpWatts: 18, cpuAffinityCores: 0)},
      );
      final resolved = profiles.resolveConfigForGame('game:1');
      expect(resolved, profiles.effectiveFor('game:1'));
      expect(resolved.fpsLimit, 60);
      expect(resolved.tdpWatts, 18);
      expect(resolved.cpuAffinityCores, 0);
    });

    test('field and enhancement helpers update immutably', () {
      var profiles = PerfProfiles.empty
          .withGlobalField(PerfField.fpsLimit, 60)
          .withGlobalField(PerfField.cpuAffinityCores, 4)
          .withGlobalEnhancement('mako', 'on')
          .withGameField('g', PerfField.tdpWatts, 20)
          .withGameEnhancement('g', 'mako_output', 'x3');

      final before = profiles.resolveConfigForGame('g');
      expect(before.fpsLimit, 60);
      expect(before.tdpWatts, 20);
      expect(before.cpuAffinityCores, 4);
      expect(before.enhancements, {'mako': 'on', 'mako_output': 'x3'});

      profiles = profiles
          .withoutGameField('g', PerfField.tdpWatts)
          .withoutGameEnhancement('g', 'mako_output');
      final after = profiles.resolveConfigForGame('g');
      expect(after.tdpWatts, isNull);
      expect(after.fpsLimit, 60);
      expect(after.enhancements, {'mako': 'on'});
    });

    test('withoutApp / resetApp drops game override', () {
      final store = MemoryPerfProfileStore(
        const PerfProfiles(
          global: GamePerfProfile(fpsLimit: 60, cpuAffinityCores: 4),
          apps: {'g': GamePerfProfile(fpsLimit: 30, cpuAffinityCores: 2)},
        ),
      );
      expect(store.profiles.withoutApp('g').apps, isEmpty);
      expect(store.profiles.withoutApp('g').global.fpsLimit, 60);
    });
  });

  group('FilePerfProfileStore v1/v2 compatibility', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('perf_v2'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('reads v1 file without version or cpuAffinityCores', () async {
      final file = File('${dir.path}/perf_profiles.json');
      file.writeAsStringSync(
        jsonEncode({
          'global': {
            'enabled': true,
            'fpsLimit': 60,
            'enhancements': {'mako': 'on'},
          },
          'apps': {
            'steam:42': {'enabled': true, 'tdpWatts': 15},
          },
        }),
      );
      final store = FilePerfProfileStore(path: file.path);
      final loaded = await store.read();
      expect(loaded.global.fpsLimit, 60);
      expect(loaded.global.cpuAffinityCores, isNull);
      expect(loaded.global.enhancements, {'mako': 'on'});
      expect(loaded.apps['steam:42']?.tdpWatts, 15);
      expect(loaded.apps['steam:42']?.cpuAffinityCores, isNull);
    });

    test(
      'writes version 2 and round-trips cpuAffinityCores including 0',
      () async {
        final file = File('${dir.path}/perf_profiles.json');
        final store = FilePerfProfileStore(path: file.path);
        const profiles = PerfProfiles(
          global: GamePerfProfile(
            fpsLimit: 60,
            cpuAffinityCores: 4,
            enhancements: {'mako': 'on'},
          ),
          apps: {
            'g:all': GamePerfProfile(cpuAffinityCores: 0),
            'g:two': GamePerfProfile(cpuAffinityCores: 2),
          },
        );
        await store.write(profiles);
        final raw = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
        expect(raw['version'], 2);

        final back = await store.read();
        expect(back, profiles);
        expect(back.global.cpuAffinityCores, 4);
        expect(back.apps['g:all']?.cpuAffinityCores, 0);
        expect(back.apps['g:two']?.cpuAffinityCores, 2);
      },
    );
  });

  group('PerfProfilesNotifier migration & helpers', () {
    test(
      'migrates Settings.enhancements into global when empty and persists',
      () async {
        final store = MemoryPerfProfileStore(
          const PerfProfiles(global: GamePerfProfile(fpsLimit: 60)),
        );
        final container = ProviderContainer(
          overrides: [
            configProvider.overrideWith(
              () => _Config(
                const Settings(
                  enhancements: {'mako': 'on', 'mako_output': 'x2'},
                ),
              ),
            ),
            perfProfileStoreProvider.overrideWithValue(store),
          ],
        );
        addTearDown(container.dispose);

        await container.read(configProvider.future);
        final loaded = await container.read(perfProfilesProvider.future);
        await pumpEventQueue();

        expect(loaded.global.fpsLimit, 60);
        expect(loaded.global.enhancements, {'mako': 'on', 'mako_output': 'x2'});
        expect(store.profiles.global.enhancements, {
          'mako': 'on',
          'mako_output': 'x2',
        });
      },
    );

    test('does not overwrite non-empty global.enhancements on build', () async {
      final store = MemoryPerfProfileStore(
        const PerfProfiles(
          global: GamePerfProfile(enhancements: {'mako': 'off'}),
        ),
      );
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(
            () => _Config(const Settings(enhancements: {'mako': 'on'})),
          ),
          perfProfileStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(container.dispose);

      await container.read(configProvider.future);
      final loaded = await container.read(perfProfilesProvider.future);
      expect(loaded.global.enhancements, {'mako': 'off'});
    });

    test(
      'notifier helpers update state and resetApp removes override',
      () async {
        final store = MemoryPerfProfileStore();
        final container = ProviderContainer(
          overrides: [
            configProvider.overrideWith(() => _Config(const Settings())),
            perfProfileStoreProvider.overrideWithValue(store),
          ],
        );
        addTearDown(container.dispose);

        await container.read(configProvider.future);
        await container.read(perfProfilesProvider.future);
        final notifier = container.read(perfProfilesProvider.notifier);

        await notifier.setGlobalField(PerfField.cpuAffinityCores, 4);
        await notifier.setGlobalEnhancement('mako', 'on');
        await notifier.setGameField('g', PerfField.cpuAffinityCores, 0);
        await notifier.setGameEnhancement('g', 'mako_output', 'x3');

        final resolved = notifier.resolveConfigForGame('g');
        expect(resolved.cpuAffinityCores, 0);
        expect(resolved.enhancements, {'mako': 'on', 'mako_output': 'x3'});

        await notifier.clearGameField('g', PerfField.cpuAffinityCores);
        await notifier.clearGameEnhancement('g', 'mako_output');
        expect(notifier.resolveConfigForGame('g').cpuAffinityCores, 4);
        expect(notifier.resolveConfigForGame('g').enhancements, {'mako': 'on'});

        await notifier.resetApp('g');
        expect(store.profiles.apps, isEmpty);
      },
    );
  });

  group('GameConfig 4-category schema & navigation', () {
    test(
      'buildGameConfigCategories adapts to scope and controller support',
      () {
        expect(
          buildGameConfigCategories(
            includeResetAll: false,
            includeControllerProfile: false,
          ),
          [GameConfigCategory.performance, GameConfigCategory.graphics],
        );
        expect(
          buildGameConfigCategories(
            includeResetAll: false,
            includeControllerProfile: true,
          ),
          [
            GameConfigCategory.performance,
            GameConfigCategory.graphics,
            GameConfigCategory.controller,
          ],
        );
        expect(
          buildGameConfigCategories(
            includeResetAll: true,
            includeControllerProfile: true,
          ),
          [
            GameConfigCategory.performance,
            GameConfigCategory.graphics,
            GameConfigCategory.controller,
            GameConfigCategory.summary,
          ],
        );
      },
    );

    test(
      'completeMode toggles advanced performance and OptiScaler options',
      () {
        final simplePerf = buildGameConfigCategoryItems(
          GameConfigCategory.performance,
          includeResetAll: false,
          completeMode: false,
        ).whereType<GameConfigPerfItem>().map((i) => i.field).toList();
        final completePerf = buildGameConfigCategoryItems(
          GameConfigCategory.performance,
          includeResetAll: false,
        ).whereType<GameConfigPerfItem>().map((i) => i.field).toList();

        expect(simplePerf, isNot(contains(PerfField.gpuClockMhz)));
        expect(simplePerf, isNot(contains(PerfField.cpuBoost)));
        expect(
          completePerf,
          containsAll([
            PerfField.gpuClockMhz,
            PerfField.cpuBoost,
            PerfField.smtEnabled,
            PerfField.cpuAffinityCores,
            PerfField.epp,
          ]),
        );

        final simpleOpti = buildGameConfigCategoryItems(
          GameConfigCategory.graphics,
          includeResetAll: false,
          completeMode: false,
        ).whereType<GameConfigEnhancementItem>().map((i) => i.option).toList();
        final completeOpti = buildGameConfigCategoryItems(
          GameConfigCategory.graphics,
          includeResetAll: false,
        ).whereType<GameConfigEnhancementItem>().map((i) => i.option).toList();

        expect(simpleOpti, contains(optiscalerUpscaler));
        expect(simpleOpti, isNot(contains(optiscalerFrameGen)));
        expect(completeOpti, contains(optiscalerFrameGen));
      },
    );

    test('gameConfigGraphicsWarnings detects FSR+OptiScaler and dual FG', () {
      final fsrAndOpti = gameConfigGraphicsWarnings(
        effectiveProfile: const GamePerfProfile(
          scalingFilter: ScalingFilter.fsr,
        ),
        effectiveEnhancements: const EnhancementValues({
          'optiscaler_upscaler': 'fsr31',
        }),
        missing: const {},
      );
      expect(fsrAndOpti.length, 1);
      expect(fsrAndOpti.first, contains('Gamescope FSR'));

      final dualFg = gameConfigGraphicsWarnings(
        effectiveProfile: GamePerfProfile.empty,
        effectiveEnhancements: const EnhancementValues({
          'mako': 'on',
          'mako_output': 'x2',
          'optiscaler_frame_gen': 'optifg',
        }),
        missing: const {},
      );
      expect(dualFg.length, 1);
      expect(dualFg.first, contains('MAKO and OptiScaler'));

      final clean = gameConfigGraphicsWarnings(
        effectiveProfile: const GamePerfProfile(
          scalingFilter: ScalingFilter.linear,
        ),
        effectiveEnhancements: const EnhancementValues({
          'mako': 'on',
          'mako_output': 'x2',
          'optiscaler_upscaler': 'fsr31',
          'optiscaler_frame_gen': 'nofg',
        }),
        missing: const {},
      );
      expect(clean, isEmpty);
    });

    test('buildGameConfigOverrides lists only active per-game overrides', () {
      final empty = buildGameConfigOverrides(
        gameOverride: null,
        controllerOverride: null,
        strings: const AppStrings('en'),
      );
      expect(empty, isEmpty);

      final entries = buildGameConfigOverrides(
        gameOverride: const GamePerfProfile(
          fpsLimit: 40,
          enhancements: {'mako_output': 'x3'},
        ),
        controllerOverride: ControllerProfile(
          targetGamepad: GamepadTarget.ds5,
          paddleMappings: const {'LeftPaddle1': 'South'},
        ),
        strings: const AppStrings('en'),
      );
      expect(entries.map((e) => e.category).toList(), [
        GameConfigCategory.performance,
        GameConfigCategory.graphics,
        GameConfigCategory.controller,
        GameConfigCategory.controller,
      ]);
      expect(entries[0].valueText, '40 FPS');
      expect(entries[1].valueText, '×3');
      expect(entries[2].valueText, 'DualSense');
      expect(entries[3].valueText, 'South');
    });

    test(
      'sidebar/content navigation, L/R switching and no circular dependency',
      () async {
        const game = CatalogApplicationAdapter(
          namespace: 'local',
          sourceId: 'prey',
          title: 'Prey',
          source: CatalogSource(kind: CatalogSourceKind.local),
          launchSpec: ApplicationLaunchSpec(executable: 'prey'),
        );
        final container = ProviderContainer(
          overrides: [
            configProvider.overrideWith(
              () => _Config(const Settings(quickMenuComplete: true)),
            ),
            controllerProfilePortProvider.overrideWithValue(
              const _FakeControllerProfilePort(supported: true),
            ),
            enhancementPortsProvider.overrideWithValue(const []),
          ],
        );
        addTearDown(container.dispose);

        await container.read(configProvider.future);
        await container.read(perfProfilesProvider.future);

        final shell = container.read(shellControllerProvider.notifier);
        shell.openGameConfig(game: game);

        final press = shell.navigate;
        expect(container.read(gameConfigNavProvider).onContent, isFalse);
        expect(container.read(gameConfigCategoriesProvider), [
          GameConfigCategory.performance,
          GameConfigCategory.graphics,
          GameConfigCategory.controller,
          GameConfigCategory.summary,
        ]);

        // Down in sidebar moves to Graphics.
        press(NavKey.down);
        expect(
          container.read(gameConfigActiveCategoryProvider),
          GameConfigCategory.graphics,
        );

        // Right or A enters content.
        press(NavKey.right);
        expect(container.read(gameConfigNavProvider).onContent, isTrue);

        // R switches directly to Controller & Gyro and resets rowIndex to 0.
        press(NavKey.r);
        expect(
          container.read(gameConfigActiveCategoryProvider),
          GameConfigCategory.controller,
        );
        expect(container.read(gameConfigNavProvider).rowIndex, 0);

        // R again goes to Summary.
        press(NavKey.r);
        expect(
          container.read(gameConfigActiveCategoryProvider),
          GameConfigCategory.summary,
        );
        expect(container.read(gameConfigCategoryItemsProvider), [
          isA<GameConfigResetAllItem>(),
        ]);

        // B from content returns to sidebar.
        press(NavKey.b);
        expect(container.read(gameConfigNavProvider).onContent, isFalse);

        // L moves back to Controller & Gyro.
        press(NavKey.l);
        expect(
          container.read(gameConfigActiveCategoryProvider),
          GameConfigCategory.controller,
        );
      },
    );
  });
}

class _FakeControllerProfilePort implements ControllerProfilePort {
  const _FakeControllerProfilePort({required this.supported});

  final bool supported;

  @override
  bool get isSupported => supported;

  @override
  Future<void> setTargetGamepad(GamepadTarget target) async {}

  @override
  Future<void> setPaddleMappings(Map<String, String> mappings) async {}

  @override
  Future<void> setGyroConfig(GyroConfig config) async {}
}
