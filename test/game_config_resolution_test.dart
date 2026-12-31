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
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/graphics_status.dart';
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_machine.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_values.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/hardware_tuning_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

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

        Future<GamePerfProfile> effective() async => (await container.read(
          perfProfilesProvider.future,
        )).effectiveFor('g');
        final resolved = await effective();
        expect(resolved.cpuAffinityCores, 0);
        expect(resolved.enhancements, {'mako': 'on', 'mako_output': 'x3'});

        await notifier.clearGameField('g', PerfField.cpuAffinityCores);
        await notifier.clearGameEnhancement('g', 'mako_output');
        expect((await effective()).cpuAffinityCores, 4);
        expect((await effective()).enhancements, {'mako': 'on'});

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

        // The mock-up always shows the GPU clock, the boost and SMT.
        expect(
          simplePerf,
          containsAll([
            PerfField.gpuClockMhz,
            PerfField.cpuBoost,
            PerfField.smtEnabled,
          ]),
        );
        for (final field in [
          PerfField.cpuCores,
          PerfField.cpuAffinityCores,
          PerfField.epp,
        ]) {
          expect(simplePerf, isNot(contains(field)));
        }
        expect(
          completePerf,
          containsAll([
            PerfField.gpuClockMhz,
            PerfField.cpuBoost,
            PerfField.smtEnabled,
            PerfField.cpuCores,
            PerfField.cpuAffinityCores,
            PerfField.epp,
          ]),
        );

        final cpuCoresSummary = buildGameConfigOverrides(
          gameOverride: const GamePerfProfile(cpuCores: 6),
          controllerOverride: null,
          strings: const AppStrings('en'),
        );
        expect(cpuCoresSummary, hasLength(1));
        expect(cpuCoresSummary.single.category, GameConfigCategory.performance);
        expect(cpuCoresSummary.single.label, 'CPU cores');

        bool affinityEnabled(CatalogApplication? game) => GameConfigValues(
          game: game,
          perf: PerfProfiles.empty,
          controllers: ControllerProfiles.empty,
          globalTarget: GamepadTarget.xb360,
          gyroCapabilities: const GyroFallbackCapabilities(),
          missing: const {},
          obstacles: const {},
          machine: const GameConfigMachine(),
          hdr: const ToggleUnknown(),
          pins: const [],
          strings: const AppStrings('en'),
        ).rowOf(GameConfigPerfItem(field: PerfField.cpuAffinityCores)).enabled;

        expect(affinityEnabled(null), isTrue);
        expect(
          affinityEnabled(
            const CatalogApplicationAdapter(
              namespace: 'steam',
              sourceId: '1',
              title: 'Steam game',
              source: CatalogSource(kind: CatalogSourceKind.steam),
              launchSpec: ApplicationLaunchSpec(
                executable: 'steam',
                steamAppId: 1,
              ),
            ),
          ),
          isFalse,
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

    test(
      'gameConfigCategoryItemsProvider shows Advanced rows even when quickMenuComplete is false',
      () async {
        final container = ProviderContainer(
          overrides: [
            configProvider.overrideWith(() => _Config(const Settings())),
            controllerProfilePortProvider.overrideWithValue(
              const _FakeControllerProfilePort(supported: false),
            ),
            enhancementPortsProvider.overrideWithValue(const []),
          ],
        );
        addTearDown(container.dispose);

        await container.read(configProvider.future);
        await container.read(perfProfilesProvider.future);

        final perfFields = container
            .read(gameConfigCategoryItemsProvider)
            .whereType<GameConfigPerfItem>()
            .map((i) => i.field)
            .toList();
        expect(
          perfFields,
          containsAll([
            PerfField.tdpBoostCapped,
            PerfField.tdpSpptWatts,
            PerfField.tdpFpptWatts,
            PerfField.thermalLimitC,
            PerfField.cpuMaxFreqMhz,
            PerfField.cpuCores,
            PerfField.cpuAffinityCores,
            PerfField.epp,
          ]),
        );
      },
    );

    test('graphicsWarnings detects FSR+OptiScaler and dual FG', () {
      final fsrAndOpti = graphicsWarnings(
        filter: ScalingFilter.fsr,
        values: const EnhancementValues({'optiscaler_upscaler': 'fsr31'}),
        missing: const {},
      );
      expect(fsrAndOpti.length, 1);
      expect(fsrAndOpti.first, contains('Gamescope FSR'));

      final dualFg = graphicsWarnings(
        filter: null,
        values: const EnhancementValues({
          'mako': 'on',
          'mako_output': 'x2',
          'optiscaler_frame_gen': 'optifg',
        }),
        missing: const {},
      );
      expect(dualFg.length, 1);
      expect(dualFg.first, contains('MAKO and OptiScaler'));

      final clean = graphicsWarnings(
        filter: ScalingFilter.linear,
        values: const EnhancementValues({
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
          keyboardNav: true,
          paddleMappings: const {'LeftPaddle1': 'South'},
        ),
        strings: const AppStrings('en'),
      );
      expect(entries.map((e) => e.category).toList(), [
        GameConfigCategory.performance,
        GameConfigCategory.graphics,
        GameConfigCategory.controller,
        GameConfigCategory.controller,
        GameConfigCategory.controller,
      ]);
      expect(entries[0].valueText, '40 FPS');
      expect(entries[1].valueText, '×3');
      expect(entries[2].valueText, 'DualSense');
      expect(entries[3].target, const GameConfigKeyboardNavItem());
      expect(entries[3].valueText, 'On');
      expect(entries[3].globalText, 'Off');
      expect(entries[4].valueText, 'South');

      final controllerItems = buildGameConfigCategoryItems(
        GameConfigCategory.controller,
        includeResetAll: false,
        includeControllerProfile: true,
      );
      expect(controllerItems[0], isA<GameConfigControllerTargetItem>());
      expect(controllerItems[1], isA<GameConfigKeyboardNavItem>());
    });

    test(
      'sidebar/content navigation, L/R switching and no circular dependency',
      () async {
        const game = CatalogApplicationAdapter(
          namespace: 'local',
          sourceId: 'prey',
          title: 'Prey',
          source: CatalogSource(kind: CatalogSourceKind.manual),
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

    test(
      'unsupported InputPlumber gyro rows stay listed, for the page to dim them',
      () {
        const inputPlumberCaps = GyroFallbackCapabilities(
          supportsActivation: false,
          supportsInvertY: false,
          supportsStickSensitivity: false,
        );

        // Mouse mode: sensitivity works via speed_pps, activation & invertY listed
        // (GameConfigValues dims them with the reason).
        final mouseItems = buildGameConfigCategoryItems(
          GameConfigCategory.controller,
          includeResetAll: false,
          includeControllerProfile: true,
          includeGyroFallbackDetails: true,
          gyroMode: GyroMode.asMouse,
          gyroCapabilities: inputPlumberCaps,
        );
        expect(mouseItems.whereType<GameConfigGyroModeItem>(), hasLength(1));
        expect(
          mouseItems.whereType<GameConfigGyroModeItem>().single.description,
          contains('stays active'),
        );
        expect(
          mouseItems.whereType<GameConfigGyroSensitivityItem>(),
          hasLength(1),
        );
        expect(
          mouseItems.whereType<GameConfigGyroActivationItem>(),
          hasLength(1),
        );
        expect(mouseItems.whereType<GameConfigGyroInvertYItem>(), hasLength(1));

        // Right stick mode: the same three rows.
        final stickItems = buildGameConfigCategoryItems(
          GameConfigCategory.controller,
          includeResetAll: false,
          includeControllerProfile: true,
          includeGyroFallbackDetails: true,
          gyroMode: GyroMode.asRightStick,
          gyroCapabilities: inputPlumberCaps,
        );
        expect(
          stickItems.whereType<GameConfigGyroActivationItem>(),
          hasLength(1),
        );
        expect(
          stickItems.whereType<GameConfigGyroSensitivityItem>(),
          hasLength(1),
        );
        expect(stickItems.whereType<GameConfigGyroInvertYItem>(), hasLength(1));

        // Default full capabilities: all three rows visible in both fallback modes.
        final fullStickItems = buildGameConfigCategoryItems(
          GameConfigCategory.controller,
          includeResetAll: false,
          includeControllerProfile: true,
          includeGyroFallbackDetails: true,
          gyroMode: GyroMode.asRightStick,
        );
        expect(
          fullStickItems.whereType<GameConfigGyroActivationItem>(),
          hasLength(1),
        );
        expect(
          fullStickItems.whereType<GameConfigGyroSensitivityItem>(),
          hasLength(1),
        );
        expect(
          fullStickItems.whereType<GameConfigGyroInvertYItem>(),
          hasLength(1),
        );

        // Off mode hides all fallback rows regardless of capabilities.
        final offItems = buildGameConfigCategoryItems(
          GameConfigCategory.controller,
          includeResetAll: false,
          includeControllerProfile: true,
          gyroMode: GyroMode.off,
        );
        expect(offItems.whereType<GameConfigGyroActivationItem>(), isEmpty);
        expect(offItems.whereType<GameConfigGyroSensitivityItem>(), isEmpty);
        expect(offItems.whereType<GameConfigGyroInvertYItem>(), isEmpty);

        // displayScalePercent description clarifies QT/GDK vs Gamescope render res.
        final displayScale =
            buildGameConfigCategoryItems(
              GameConfigCategory.graphics,
              includeResetAll: false,
            ).whereType<GameConfigPerfItem>().firstWhere(
              (i) => i.field == PerfField.displayScalePercent,
            );
        expect(displayScale.description, contains('QT/GDK'));
        expect(displayScale.description, contains('Gamescope'));

        // buildGameConfigOverrides respects gyroCapabilities.
        final limitedSummary = buildGameConfigOverrides(
          gameOverride: null,
          controllerOverride: ControllerProfile(
            gyro: const GyroConfig(
              mode: GyroMode.asRightStick,
              activation: GyroActivation.holdL1,
              sensitivityPercent: 150,
              invertY: true,
            ),
          ),
          strings: const AppStrings('en'),
          gyroCapabilities: inputPlumberCaps,
        );
        expect(limitedSummary.map((e) => e.label), ['Gyro mode']);

        final mouseSummary = buildGameConfigOverrides(
          gameOverride: null,
          controllerOverride: ControllerProfile(
            gyro: const GyroConfig(
              mode: GyroMode.asMouse,
              activation: GyroActivation.holdL1,
              sensitivityPercent: 150,
              invertY: true,
            ),
          ),
          strings: const AppStrings('en'),
          gyroCapabilities: inputPlumberCaps,
        );
        expect(mouseSummary.map((e) => e.label), [
          'Gyro mode',
          'Gyro sensitivity',
        ]);
      },
    );

    test(
      'gameConfigValuesProvider dims what gyroCapabilities rules out',
      () async {
        final container = ProviderContainer(
          overrides: [
            controllerProfilePortProvider.overrideWithValue(
              const _FakeControllerProfilePort(
                supported: true,
                gyroCapabilities: GyroFallbackCapabilities(
                  supportsActivation: false,
                  supportsInvertY: false,
                  supportsStickSensitivity: false,
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final profiles = container.read(controllerProfilesProvider.notifier);
        await profiles.loaded();
        await profiles.setGlobalGyro(
          const GyroConfig(mode: GyroMode.asMouse, sensitivityPercent: 125),
        );

        final nav = container.read(gameConfigNavProvider.notifier);
        nav.openGlobal();
        nav.selectCategory(
          container
              .read(gameConfigCategoriesProvider)
              .indexOf(GameConfigCategory.controller),
        );

        final mouseItems = container.read(gameConfigCategoryItemsProvider);
        expect(
          mouseItems.whereType<GameConfigGyroSensitivityItem>(),
          hasLength(1),
        );
        String? reason(GameConfigItem item) =>
            container.read(gameConfigValuesProvider).rowOf(item).disabledReason;
        expect(reason(const GameConfigGyroActivationItem()), isNotNull);
        expect(reason(const GameConfigGyroInvertYItem()), isNotNull);
        expect(reason(const GameConfigGyroSensitivityItem()), isNull);

        await profiles.setGlobalGyro(
          const GyroConfig(
            mode: GyroMode.asRightStick,
            sensitivityPercent: 125,
          ),
        );
        expect(reason(const GameConfigGyroSensitivityItem()), isNotNull);
      },
    );

    test(
      'PerfProfilesNotifier surfaces StoreException via toastProvider',
      () async {
        final container = ProviderContainer(
          overrides: [
            perfProfileStoreProvider.overrideWithValue(_FailingPerfStore()),
          ],
        );
        addTearDown(container.dispose);

        await container.read(perfProfilesProvider.future);
        final toasts = <Toast>[];
        container.listen(toastProvider, (_, next) {
          if (next != null) toasts.add(next);
        });

        await container
            .read(perfProfilesProvider.notifier)
            .setGlobalField(PerfField.cpuCores, 4);

        expect(toasts, hasLength(1));
        expect(toasts.single.isError, isTrue);
        expect(
          toasts.single.message,
          contains('Could not save performance profiles'),
        );
        expect(toasts.single.message, contains('read-only fs'));
      },
    );
  });

  group('Hardware tuning & VRAM schema, machine and formatting', () {
    test('missingReason reflects hardware tuning capabilities', () {
      const unsupported = GameConfigMachine(read: true);
      expect(unsupported.missingReason(PerfField.vramLimitMb), isNull);
      expect(unsupported.missingReason(PerfField.tdpBoostCapped), isNotNull);
      expect(unsupported.missingReason(PerfField.tdpSpptWatts), isNotNull);
      expect(unsupported.missingReason(PerfField.tdpFpptWatts), isNotNull);
      expect(unsupported.missingReason(PerfField.thermalLimitC), isNotNull);
      expect(unsupported.missingReason(PerfField.cpuMaxFreqMhz), isNotNull);
      expect(unsupported.missingReason(PerfField.gpuClockMinMhz), isNotNull);
      expect(unsupported.missingReason(PerfField.autoTdpEnabled), isNotNull);
      expect(unsupported.missingReason(PerfField.autoTdpMinWatts), isNotNull);

      const supported = GameConfigMachine(
        read: true,
        frameRateAvailable: true,
        quick: QuickSettings(
          profiles: ['balanced', 'custom'],
          tdp: TdpRange(min: 8, max: 30, current: 15),
        ),
        cpuFreq: CpuFreqRange(minMhz: 1200, maxMhz: 3300, currentMaxMhz: 3300),
        apuPower: ApuPowerCapabilities(
          supportsSppt: true,
          supportsFppt: true,
          supportsThermalLimit: true,
          minTempC: 70,
          maxTempC: 90,
        ),
        gpuClockBounds: GpuClockBounds(minMhz: 800, maxMhz: 2700),
      );
      expect(supported.missingReason(PerfField.vramLimitMb), isNull);
      expect(supported.missingReason(PerfField.tdpBoostCapped), isNull);
      expect(supported.missingReason(PerfField.tdpSpptWatts), isNull);
      expect(supported.missingReason(PerfField.tdpFpptWatts), isNull);
      expect(supported.missingReason(PerfField.thermalLimitC), isNull);
      expect(supported.missingReason(PerfField.cpuMaxFreqMhz), isNull);
      expect(supported.missingReason(PerfField.gpuClockMinMhz), isNull);
      expect(supported.missingReason(PerfField.autoTdpEnabled), isNull);
      expect(supported.missingReason(PerfField.autoTdpMinWatts), isNull);

      const noFrameRate = GameConfigMachine(
        read: true,
        quick: QuickSettings(
          profiles: ['balanced', 'custom'],
          tdp: TdpRange(min: 8, max: 30, current: 15),
        ),
      );
      expect(
        noFrameRate.missingReason(PerfField.autoTdpEnabled),
        'This session gives no frame rate',
      );
      expect(
        noFrameRate.missingReason(PerfField.autoTdpMinWatts),
        'This session gives no frame rate',
      );
    });

    test('perfFieldChoices builds expected hardware tuning ranges', () {
      const machine = GameConfigMachine(
        read: true,
        quick: QuickSettings(
          profiles: ['custom'],
          tdp: TdpRange(min: 8, max: 30, current: 15),
        ),
        cpuFreq: CpuFreqRange(minMhz: 400, maxMhz: 1700, currentMaxMhz: 1700),
        apuPower: ApuPowerCapabilities(
          supportsSppt: true,
          supportsFppt: true,
          supportsThermalLimit: true,
          minWatts: 10,
          maxWatts: 15,
          minTempC: 70,
          maxTempC: 90,
        ),
        gpuClockBounds: GpuClockBounds(minMhz: 800, maxMhz: 1050),
      );

      expect(perfFieldChoices(PerfField.vramLimitMb, machine: machine), [
        null,
        2048,
        2560,
        3072,
        3584,
        4096,
        4608,
        5120,
        5632,
        6144,
        6656,
        7168,
        7680,
        8192,
        9216,
        10240,
        11264,
        12288,
      ]);
      expect(perfFieldChoices(PerfField.tdpSpptWatts, machine: machine), [
        null,
        10,
        11,
        12,
        13,
        14,
        15,
      ]);
      expect(perfFieldChoices(PerfField.thermalLimitC, machine: machine), [
        null,
        70,
        75,
        80,
        85,
        90,
      ]);
      // CPU max frequency is floored at 1200 MHz (never 400 MHz); per-game
      // includes explicit Auto (0), global does not.
      expect(
        perfFieldChoices(
          PerfField.cpuMaxFreqMhz,
          machine: machine,
          isGlobal: true,
        ),
        [null, 1200, 1400, 1600, 1700],
      );
      expect(perfFieldChoices(PerfField.cpuMaxFreqMhz, machine: machine), [
        null,
        0,
        1200,
        1400,
        1600,
        1700,
      ]);
      expect(
        perfFieldChoices(
          PerfField.gpuClockMinMhz,
          machine: machine,
          isGlobal: true,
        ),
        [null, 800, 900, 1000, 1050],
      );
      expect(perfFieldChoices(PerfField.gpuClockMinMhz, machine: machine), [
        null,
        0,
        800,
        900,
        1000,
        1050,
      ]);
      expect(perfFieldChoices(PerfField.autoTdpMinWatts, machine: machine), [
        null,
        for (var w = 8; w <= 20; w++) w,
      ]);
    });

    test('initialChoiceFromAuto picks safe starting values', () {
      expect(
        initialChoiceFromAuto(
          PerfField.thermalLimitC,
          choices: const [null, 65, 70, 75, 80, 85, 90, 95],
        ),
        85,
      );
      expect(
        initialChoiceFromAuto(
          PerfField.thermalLimitC,
          choices: const [null, 65, 70, 75, 80],
        ),
        80,
      );
      expect(
        initialChoiceFromAuto(
          PerfField.cpuMaxFreqMhz,
          choices: const [null, 0, 1200, 1400, 3000, 3200, 3300],
        ),
        3200,
      );
      expect(
        initialChoiceFromAuto(
          PerfField.tdpSpptWatts,
          choices: [null, for (var w = 5; w <= 45; w++) w],
          currentSplWatts: 15,
        ),
        17,
      );
      expect(
        initialChoiceFromAuto(
          PerfField.tdpSpptWatts,
          choices: [null, for (var w = 5; w <= 45; w++) w],
        ),
        17,
      );
      expect(
        initialChoiceFromAuto(
          PerfField.tdpFpptWatts,
          choices: [null, for (var w = 5; w <= 45; w++) w],
          currentSplWatts: 18,
        ),
        23,
      );
      expect(
        initialChoiceFromAuto(
          PerfField.tdpFpptWatts,
          choices: [null, for (var w = 5; w <= 45; w++) w],
        ),
        20,
      );
      expect(
        initialChoiceFromAuto(
          PerfField.tdpFpptWatts,
          choices: const [null, 10, 12, 15],
          currentSplWatts: 15,
        ),
        15,
      );
      expect(
        initialChoiceFromAuto(
          PerfField.gpuClockMinMhz,
          choices: const [null, 800, 900, 1000],
        ),
        isNull,
      );
    });

    test('autoTdpMinWatts defaults to 8 W when unset', () {
      final row = const GameConfigValues(
        game: null,
        perf: PerfProfiles.empty,
        controllers: ControllerProfiles.empty,
        globalTarget: GamepadTarget.xb360,
        gyroCapabilities: GyroFallbackCapabilities(),
        missing: {},
        obstacles: {},
        machine: GameConfigMachine(
          read: true,
          frameRateAvailable: true,
          quick: QuickSettings(
            profiles: ['custom'],
            tdp: TdpRange(min: 5, max: 30, current: 15),
          ),
        ),
        hdr: ToggleUnknown(),
        pins: [],
        strings: AppStrings('en'),
      ).rowOf(GameConfigPerfItem(field: PerfField.autoTdpMinWatts));
      expect(row.value, GamePerfProfile.defaultAutoTdpMinWatts);
      expect(row.text, '8 W');
      expect(row.overridden, isFalse);
    });

    test('VRAM manual toggle reveals slider and formats GB/Go cleanly', () {
      final hidden = buildGameConfigCategoryItems(
        GameConfigCategory.performance,
        includeResetAll: false,
      );
      expect(hidden.whereType<GameConfigVramManualItem>(), hasLength(1));
      expect(
        hidden.any(
          (i) => i is GameConfigPerfItem && i.field == PerfField.vramLimitMb,
        ),
        isFalse,
      );

      final shown = buildGameConfigCategoryItems(
        GameConfigCategory.performance,
        includeResetAll: false,
        vramManual: true,
      );
      final slider = shown.whereType<GameConfigPerfItem>().firstWhere(
        (i) => i.field == PerfField.vramLimitMb,
      );
      expect(slider.isSlider, isTrue);

      const en = AppStrings('en');
      const fr = AppStrings('fr');
      expect(formatPerfFieldValue(PerfField.vramLimitMb, 6144, en), '6 GB');
      expect(formatPerfFieldValue(PerfField.vramLimitMb, 6144, fr), '6 Go');
      expect(formatPerfFieldValue(PerfField.vramLimitMb, 6656, en), '6.5 GB');
      expect(formatPerfFieldValue(PerfField.vramLimitMb, 6656, fr), '6,5 Go');
      expect(formatPerfFieldValue(PerfField.vramLimitMb, 0, en), 'Automatic');
      expect(formatPerfFieldValue(PerfField.thermalLimitC, 85, en), '85 °C');
      expect(
        formatPerfFieldValue(PerfField.cpuMaxFreqMhz, 3200, en),
        '3200 MHz',
      );
    });
  });
}

class _FakeControllerProfilePort implements ControllerProfilePort {
  const _FakeControllerProfilePort({
    required this.supported,
    this.gyroCapabilities = const GyroFallbackCapabilities(),
  });

  final bool supported;

  @override
  bool get isSupported => supported;

  @override
  final GyroFallbackCapabilities gyroCapabilities;

  @override
  Future<void> setTargetGamepad(GamepadTarget target) async {}

  @override
  Future<void> setPaddleMappings(Map<String, String> mappings) async {}

  @override
  Future<void> setGyroConfig(GyroConfig config) async {}

  @override
  Future<void> setKeyboardNav(bool enabled) async {}
}

class _FailingPerfStore implements PerfProfileStore {
  @override
  Future<PerfProfiles> read() async => PerfProfiles.empty;

  @override
  Future<void> write(PerfProfiles profiles) async {
    throw const StoreException('read-only fs');
  }
}
