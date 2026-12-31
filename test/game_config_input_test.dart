// The game configuration driven as a player would: one cursor and one set of
// actions for the page inside Settings and the full-screen one.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_actions.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_machine.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_values.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_touch.dart';
import 'package:switch_launcher/src/features/game_config/presentation/game_config_rows.dart';
import 'package:switch_launcher/src/features/game_config/presentation/game_config_view.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/machine_readings.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_schema.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/hardware_tuning_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/providers/system_toggles_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

import 'support/game_config_preview.dart';

class _Config extends ConfigNotifier {
  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: const Settings(quickMenuComplete: true),
    sections: const [],
  );
}

class _Quick implements QuickSettingsPort {
  final log = <String>[];
  String profile = 'balanced';
  bool refuses = false;

  /// Holds the writes back until completed.
  Completer<void>? gate;

  Future<void> _write(String entry) async {
    log.add(entry);
    await gate?.future;
    if (refuses) {
      throw const QuickSettingsException(QuickSetting.cpuBoost, 'refused');
    }
  }

  @override
  Future<QuickSettings> read() async => QuickSettings(
    profiles: const ['low-power', 'balanced', 'performance', 'custom'],
    profile: profile,
    tdp: profile == 'custom'
        ? const TdpRange(min: 8, max: 30, current: 15)
        : null,
    gpuClock: const GpuClockRange(
      min: 800,
      max: 2700,
      current: 1600,
      manual: false,
    ),
    cpuBoost: true,
  );

  @override
  Future<TdpRange?> readTdp() async => (await read()).tdp;

  @override
  Future<void> setPerformanceProfile(String id) async {
    await _write('profile:$id');
    profile = id;
  }

  @override
  Future<void> setTdp(int watts) => _write('tdp:$watts');

  @override
  Future<void> setGpuClock(int? mhz) => _write('gpu:$mhz');

  @override
  Future<void> setCpuBoost({required bool enabled}) => _write('boost:$enabled');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

class _Display implements DisplayPerfPort {
  @override
  Future<DisplayPerfState> read() async => const DisplayPerfState(
    fpsLimit: 0,
    refreshRate: 144,
    screenRates: [60, 144],
  );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

class _Toggles implements SystemTogglesPort {
  final written = <SystemToggle>[];

  @override
  Future<SystemToggleState> read(SystemToggle toggle) async =>
      const ToggleReady(on: false);

  @override
  Future<void> write(SystemToggle toggle, {required bool on}) async {
    written.add(toggle);
    throw SystemToggleException(toggle, 'Not available on this machine');
  }
}

class _Pad implements ControllerProfilePort {
  bool refuses = false;

  @override
  bool get isSupported => true;

  @override
  GyroFallbackCapabilities get gyroCapabilities =>
      const GyroFallbackCapabilities();

  Future<void> _write() async {
    if (refuses) throw StateError('refused');
  }

  @override
  Future<void> setTargetGamepad(GamepadTarget target) => _write();

  @override
  Future<void> setPaddleMappings(Map<String, String> mappings) => _write();

  @override
  Future<void> setGyroConfig(GyroConfig config) => _write();

  @override
  Future<void> setKeyboardNav(bool enabled) => _write();
}

CatalogApplication _of(CatalogSourceKind kind, String id) =>
    CatalogApplicationAdapter(
      namespace: kind.name,
      sourceId: id,
      title: id,
      source: CatalogSource(kind: kind),
      launchSpec: ApplicationLaunchSpec(executable: id),
    );

void main() {
  late _Quick quick;
  late _Toggles toggles;
  late _Pad pad;
  final prey = previewGame('prey', 'Prey');

  Future<ProviderContainer> start({
    PerfProfiles profiles = PerfProfiles.empty,
    List<CatalogApplication>? catalog,
  }) async {
    quick = _Quick();
    toggles = _Toggles();
    pad = _Pad();
    final container = ProviderContainer(
      overrides: [
        configProvider.overrideWith(_Config.new),
        catalogApplicationsProvider.overrideWithValue(
          catalog ?? [previewMoonlight, prey],
        ),
        enhancementPortsProvider.overrideWithValue(const []),
        perfProfileStoreProvider.overrideWithValue(
          MemoryPerfProfileStore(profiles),
        ),
        quickSettingsPortProvider.overrideWithValue(quick),
        displayPerfPortProvider.overrideWithValue(_Display()),
        systemTogglesPortProvider.overrideWithValue(toggles),
        controllerProfilePortProvider.overrideWithValue(pad),
        quickDelayProvider.overrideWithValue((_) async {}),
      ],
    );
    addTearDown(container.dispose);
    await container.read(configProvider.future);
    await container.read(perfProfilesProvider.future);
    await container.read(controllerProfilesProvider.notifier).loaded();
    // Settles the profile of the home before the test acts.
    container.read(shellControllerProvider);
    await pumpEventQueue();
    await container
        .read(machineReadingsProvider.notifier)
        .read(gameConfigReadings);
    await container.read(cpuFreqRangeProvider.future);
    await container.read(apuPowerCapabilitiesProvider.future);
    await container.read(gpuClockBoundsProvider.future);
    quick.log.clear();
    return container;
  }

  final category = kSettingsSchema.indexWhere((c) => c.embedsGameConfig);
  void Function(NavKey) keys(ProviderContainer c) =>
      c.read(shellControllerProvider.notifier).navigate;
  GameConfigNavState nav(ProviderContainer c) => c.read(gameConfigNavProvider);
  void focus(ProviderContainer c, bool Function(GameConfigItem) test) => expect(
    c.read(gameConfigNavProvider.notifier).focusItem(test),
    greaterThanOrEqualTo(0),
  );
  bool Function(GameConfigItem) field(PerfField field) =>
      (item) => item is GameConfigPerfItem && item.field == field;
  GameConfigRow rowOf(ProviderContainer c, bool Function(GameConfigItem) test) {
    focus(c, test);
    return c
        .read(gameConfigValuesProvider)
        .rowOf(c.read(gameConfigFocusedItemProvider)!);
  }

  void openEmbedded(ProviderContainer c) {
    c.read(shellControllerProvider.notifier).openSettings();
    c.read(settingsNavProvider.notifier).selectCategory(category);
  }

  group('inside Settings', () {
    test('the pad reaches every part of the page and comes back', () async {
      final c = await start();
      openEmbedded(c);
      final press = keys(c);
      press(NavKey.right);
      expect(c.read(settingsNavProvider).onContent, isTrue);
      expect(nav(c).onContent, isTrue);
      expect(nav(c).rowIndex, 0);

      press(NavKey.down);
      expect(nav(c).rowIndex, 1);
      press(NavKey.up);
      press(NavKey.up);
      expect(nav(c).area, GameConfigArea.categories);
      press(NavKey.right);
      expect(
        c.read(gameConfigActiveCategoryProvider),
        GameConfigCategory.graphics,
      );
      press(NavKey.up);
      expect(nav(c).area, GameConfigArea.scope);
      press(NavKey.right);
      expect(nav(c).mode, PerGameConfig(previewMoonlight));
      press(NavKey.down);
      press(NavKey.down);
      expect(nav(c).onContent, isTrue);

      press(NavKey.b);
      expect(c.read(settingsNavProvider).onContent, isFalse);
      expect(c.read(settingsNavProvider).categoryIndex, category);
      expect(c.read(shellControllerProvider), ShellMode.settings);
    });

    test('left of the first tab is the sidebar', () async {
      final c = await start();
      openEmbedded(c);
      final press = keys(c);
      press(NavKey.a);
      press(NavKey.up);
      press(NavKey.left);
      expect(c.read(settingsNavProvider).onContent, isFalse);
    });

    test('"Full-screen view" comes back to Settings where it was', () async {
      final c = await start();
      openEmbedded(c);
      final press = keys(c);
      press(NavKey.right);
      press(NavKey.up);
      press(NavKey.up);
      // Global, Moonlight, Prey, then the button.
      press(NavKey.right);
      press(NavKey.right);
      press(NavKey.right);
      expect(nav(c).area, GameConfigArea.fullScreen);
      press(NavKey.a);
      expect(c.read(shellControllerProvider), ShellMode.gameConfig);
      expect(nav(c).mode, PerGameConfig(prey));
      press(NavKey.b);
      expect(c.read(shellControllerProvider), ShellMode.settings);
      expect(c.read(settingsNavProvider).categoryIndex, category);
    });

    test('a finger takes the cursor along and uses the same actions', () async {
      final c = await start();
      openEmbedded(c);
      final touch = c.read(shellControllerProvider.notifier).touch;
      void tap(GameConfigTouch target) =>
          touch(TouchItem(TouchArea.choice, target));
      tap(TouchScope(prey));
      expect(c.read(settingsNavProvider).onContent, isTrue);
      expect(nav(c).mode, PerGameConfig(prey));
      tap(const TouchValue('perf.performanceProfile', 'performance'));
      await pumpEventQueue();
      GamePerfProfile? own() =>
          c.read(perfProfilesProvider).requireValue.apps[prey.id];
      expect(own()?.performanceProfile, 'performance');
      tap(const TouchRow('perf.cpuBoost'));
      await pumpEventQueue();
      expect(own()?.cpuBoost, isFalse);
      tap(const TouchReset('perf.cpuBoost'));
      await pumpEventQueue();
      expect(own()?.cpuBoost, isNull);
    });
  });

  group('scopes', () {
    test('every source of the catalogue is offered, with its own id', () async {
      final catalog = [
        _of(CatalogSourceKind.steam, 'portal'),
        _of(CatalogSourceKind.flatpak, 'balatro'),
        _of(CatalogSourceKind.emulation, 'zelda'),
        _of(CatalogSourceKind.manual, 'kodi'),
      ];
      final c = await start(catalog: catalog);
      expect(
        c.read(gameConfigScopesProvider).map((g) => g.id),
        catalog.map((g) => g.id),
      );
    });

    test('the open game is listed once, in the catalogue or not', () async {
      final c = await start();
      final notifier = c.read(gameConfigNavProvider.notifier);
      notifier.openForGame(previewGame('prey', 'Prey, from the home'));
      expect(c.read(gameConfigScopesProvider).map((g) => g.id), [
        previewMoonlight.id,
        prey.id,
      ]);
      final gone = previewGame('gone', 'Gone');
      notifier.openForGame(gone);
      expect(c.read(gameConfigScopesProvider).first, gone);
      expect(c.read(gameConfigScopesProvider), hasLength(3));
    });
  });

  group('values', () {
    test('a mode never comes with an invented power', () async {
      final c = await start();
      focus(c, field(PerfField.performanceProfile));
      keys(c);
      c.read(shellControllerProvider.notifier).openGameConfig(game: prey);
      focus(c, field(PerfField.performanceProfile));
      keys(c)(NavKey.right);
      await pumpEventQueue();
      final own = c.read(perfProfilesProvider).requireValue.apps[prey.id]!;
      expect(own.fields, {PerfField.performanceProfile});
    });

    test('rates and clocks are the ones the machine reports', () async {
      final c = await start(
        profiles: const PerfProfiles(global: GamePerfProfile(gpuClockMhz: 800)),
      );
      expect(rowOf(c, field(PerfField.refreshRate)).choices, [
        null,
        0,
        60,
        144,
      ]);
      final clocks = rowOf(
        c,
        field(PerfField.gpuClockMhz),
      ).choices.nonNulls.cast<int>();
      expect(clocks.first, 800);
      expect(clocks.last, 2700);
    });

    test('what the machine cannot do is dimmed, not hidden', () async {
      final c = await start();
      // No SMT nor VRS in the fakes above.
      expect(rowOf(c, field(PerfField.smtEnabled)).disabledReason, isNotNull);
      expect(rowOf(c, field(PerfField.vrs)).disabledReason, isNotNull);
      expect(rowOf(c, field(PerfField.cpuBoost)).disabledReason, isNull);
    });

    test('HDR belongs to the machine: dimmed for a game', () async {
      final c = await start();
      bool hdr(GameConfigItem item) => item is GameConfigHdrItem;
      c.read(shellControllerProvider.notifier).openGameConfig(game: prey);
      expect(rowOf(c, hdr).disabledReason, contains('global profile'));
      keys(c)(NavKey.a);
      await pumpEventQueue();
      expect(toggles.written, isEmpty);

      c.read(gameConfigNavProvider.notifier).openGlobal();
      expect(rowOf(c, hdr).disabledReason, isNull);
      keys(c)(NavKey.a);
      await pumpEventQueue();
      expect(toggles.written, [SystemToggle.hdr]);
      // The fake refuses: said, and shown as it really is.
      expect(c.read(toastProvider)?.isError, isTrue);
      expect(rowOf(c, hdr).value, isFalse);
    });
  });

  group('writes', () {
    test('a refused setting is said and goes back', () async {
      final c = await start(
        profiles: const PerfProfiles(global: GamePerfProfile(cpuBoost: true)),
      );
      quick.refuses = true;
      openEmbedded(c);
      keys(c)(NavKey.right);
      focus(c, field(PerfField.cpuBoost));
      keys(c)(NavKey.a);
      await pumpEventQueue();
      expect(quick.log, ['boost:false']);
      expect(c.read(toastProvider)?.isError, isTrue);
      expect(c.read(perfProfilesProvider).requireValue.global.cpuBoost, isTrue);
    });

    test('a held direction writes the first and the last value', () async {
      final c = await start(
        profiles: const PerfProfiles(
          global: GamePerfProfile(gpuClockMhz: 1000),
        ),
      );
      openEmbedded(c);
      keys(c)(NavKey.right);
      focus(c, field(PerfField.gpuClockMhz));
      final gate = quick.gate = Completer<void>();
      for (var i = 0; i < 4; i++) {
        keys(c)(NavKey.right);
        await pumpEventQueue();
      }
      gate.complete();
      await pumpEventQueue();
      expect(quick.log, ['gpu:1100', 'gpu:1400']);
      expect(
        c.read(perfProfilesProvider).requireValue.global.gpuClockMhz,
        1400,
      );
    });

    test('setting the power switches to the custom mode', () async {
      final c = await start(
        profiles: const PerfProfiles(
          global: GamePerfProfile(performanceProfile: 'balanced', tdpWatts: 15),
        ),
      );
      openEmbedded(c);
      keys(c)(NavKey.right);
      focus(c, field(PerfField.tdpWatts));
      // The home may have saved power through the custom mode already.
      quick.profile = 'balanced';
      keys(c)(NavKey.right);
      await pumpEventQueue();
      final global = c.read(perfProfilesProvider).requireValue.global;
      expect(global.performanceProfile, customProfile);
      expect(global.tdpWatts, 16);
      expect(quick.log, ['profile:custom', 'tdp:16']);
    });

    test('a controller that refuses keeps its profile', () async {
      final c = await start();
      pad.refuses = true;
      openEmbedded(c);
      keys(c)(NavKey.right);
      focus(c, (item) => item is GameConfigControllerTargetItem);
      keys(c)(NavKey.right);
      await pumpEventQueue();
      expect(c.read(toastProvider)?.isError, isTrue);
      expect(c.read(controllerProfilesProvider).global.targetGamepad, isNull);
    });

    test(
      'Keyboard navigation toggles on/off and Y resets the per-game override',
      () async {
        final c = await start();
        final press = keys(c);
        c.read(shellControllerProvider.notifier).openGameConfig(game: prey);
        focus(c, (item) => item is GameConfigKeyboardNavItem);

        // Default is false and not overridden.
        var row = c
            .read(gameConfigValuesProvider)
            .rowOf(const GameConfigKeyboardNavItem());
        expect(row.value, isFalse);
        expect(row.overridden, isFalse);

        // A toggles it on for this game.
        press(NavKey.a);
        await pumpEventQueue();
        expect(
          c.read(controllerProfilesProvider).apps[prey.id]?.keyboardNav,
          isTrue,
        );
        row = c
            .read(gameConfigValuesProvider)
            .rowOf(const GameConfigKeyboardNavItem());
        expect(row.value, isTrue);
        expect(row.overridden, isTrue);

        // A toggles it off (explicit false override).
        press(NavKey.a);
        await pumpEventQueue();
        expect(
          c.read(controllerProfilesProvider).apps[prey.id]?.keyboardNav,
          isFalse,
        );
        row = c
            .read(gameConfigValuesProvider)
            .rowOf(const GameConfigKeyboardNavItem());
        expect(row.value, isFalse);
        expect(row.overridden, isTrue);

        // Y resets the per-game override back to null (inherits global).
        press(NavKey.y);
        await pumpEventQueue();
        expect(
          c.read(controllerProfilesProvider).apps[prey.id]?.keyboardNav,
          isNull,
        );
        row = c
            .read(gameConfigValuesProvider)
            .rowOf(const GameConfigKeyboardNavItem());
        expect(row.value, isFalse);
        expect(row.overridden, isFalse);
      },
    );

    test('Y restores one row, A one line of the summary, X all', () async {
      final c = await start(
        profiles: PerfProfiles(
          apps: {
            prey.id: const GamePerfProfile(
              cpuBoost: false,
              gpuClockMhz: 1200,
              performanceProfile: 'performance',
            ),
          },
        ),
      );
      final press = keys(c);
      GamePerfProfile? own() =>
          c.read(perfProfilesProvider).requireValue.apps[prey.id];
      c.read(shellControllerProvider.notifier).openGameConfig(game: prey);
      focus(c, field(PerfField.cpuBoost));
      press(NavKey.y);
      await pumpEventQueue();
      expect(own()?.cpuBoost, isNull);

      focus(c, (item) => item is GameConfigOverrideItem);
      expect(c.read(gameConfigCategoryItemsProvider), hasLength(3));
      press(NavKey.a);
      await pumpEventQueue();
      expect(own()?.performanceProfile, isNull);
      expect(own()?.gpuClockMhz, 1200);

      press(NavKey.x);
      await pumpEventQueue();
      expect(own(), isNull);
    });

    test(
      'VRAM manual toggle OFF writes null when global is Auto, 0 when custom',
      () async {
        // Global is Auto: toggling per-game VRAM ON then OFF leaves no override.
        final c1 = await start(
          profiles: PerfProfiles(
            apps: {prey.id: const GamePerfProfile(vramLimitMb: 6144)},
          ),
        );
        c1.read(shellControllerProvider.notifier).openGameConfig(game: prey);
        await c1
            .read(gameConfigActionsProvider)
            .setValue(const GameConfigVramManualItem(), false);
        expect(
          c1.read(perfProfilesProvider).requireValue.apps[prey.id]?.vramLimitMb,
          isNull,
        );

        // Global is custom (6144): toggling per-game VRAM OFF writes 0.
        final c2 = await start(
          profiles: const PerfProfiles(
            global: GamePerfProfile(vramLimitMb: 6144),
          ),
        );
        c2.read(shellControllerProvider.notifier).openGameConfig(game: prey);
        await c2
            .read(gameConfigActionsProvider)
            .setValue(const GameConfigVramManualItem(), false);
        expect(
          c2.read(perfProfilesProvider).requireValue.apps[prey.id]?.vramLimitMb,
          0,
        );
      },
    );

    test(
      'clearing or resetting gpuClockMhz also clears gpuClockMinMhz',
      () async {
        final c = await start(
          profiles: PerfProfiles(
            global: const GamePerfProfile(
              gpuClockMhz: 1600,
              gpuClockMinMhz: 1000,
            ),
            apps: {
              prey.id: const GamePerfProfile(
                gpuClockMhz: 1400,
                gpuClockMinMhz: 900,
              ),
            },
          ),
        );
        c.read(shellControllerProvider.notifier).openGameConfig(game: prey);
        await c
            .read(gameConfigActionsProvider)
            .reset(GameConfigPerfItem(field: PerfField.gpuClockMhz));
        final own = c.read(perfProfilesProvider).requireValue.apps[prey.id];
        expect(own?.gpuClockMhz, isNull);
        expect(own?.gpuClockMinMhz, isNull);

        c.read(gameConfigNavProvider.notifier).openGlobal();
        await c
            .read(gameConfigActionsProvider)
            .setValue(GameConfigPerfItem(field: PerfField.gpuClockMhz), null);
        final global = c.read(perfProfilesProvider).requireValue.global;
        expect(global.gpuClockMhz, isNull);
        expect(global.gpuClockMinMhz, isNull);
      },
    );

    test(
      'stepping right from Automatic jumps to safe initial tuning values',
      () async {
        quick = _Quick();
        toggles = _Toggles();
        pad = _Pad();
        final c = ProviderContainer(
          overrides: [
            configProvider.overrideWith(_Config.new),
            catalogApplicationsProvider.overrideWithValue([
              previewMoonlight,
              prey,
            ]),
            enhancementPortsProvider.overrideWithValue(const []),
            perfProfileStoreProvider.overrideWithValue(
              MemoryPerfProfileStore(
                const PerfProfiles(global: GamePerfProfile(tdpWatts: 15)),
              ),
            ),
            quickSettingsPortProvider.overrideWithValue(quick),
            displayPerfPortProvider.overrideWithValue(_Display()),
            systemTogglesPortProvider.overrideWithValue(toggles),
            controllerProfilePortProvider.overrideWithValue(pad),
            quickDelayProvider.overrideWithValue((_) async {}),
            cpuFreqRangeProvider.overrideWith(
              (_) async => const CpuFreqRange(
                minMhz: 400,
                maxMhz: 3300,
                currentMaxMhz: 3300,
              ),
            ),
            apuPowerCapabilitiesProvider.overrideWith(
              (_) async => const ApuPowerCapabilities(
                supportsSppt: true,
                supportsFppt: true,
                supportsThermalLimit: true,
                maxWatts: 45,
              ),
            ),
            gpuClockBoundsProvider.overrideWith(
              (_) async => const GpuClockBounds(minMhz: 800, maxMhz: 2700),
            ),
          ],
        );
        addTearDown(c.dispose);
        await c.read(configProvider.future);
        await c.read(perfProfilesProvider.future);
        await c.read(controllerProfilesProvider.notifier).loaded();
        await c.read(cpuFreqRangeProvider.future);
        await c.read(apuPowerCapabilitiesProvider.future);
        await c.read(gpuClockBoundsProvider.future);
        c.read(shellControllerProvider);
        await pumpEventQueue();
        await c.read(machineReadingsProvider.notifier).read(gameConfigReadings);

        openEmbedded(c);
        keys(c)(NavKey.right);

        focus(c, field(PerfField.thermalLimitC));
        keys(c)(NavKey.right);
        await pumpEventQueue();
        expect(
          c.read(perfProfilesProvider).requireValue.global.thermalLimitC,
          85,
        );

        focus(c, field(PerfField.cpuMaxFreqMhz));
        keys(c)(NavKey.right);
        await pumpEventQueue();
        expect(
          c.read(perfProfilesProvider).requireValue.global.cpuMaxFreqMhz,
          3200,
        );

        focus(c, field(PerfField.tdpSpptWatts));
        keys(c)(NavKey.right);
        await pumpEventQueue();
        expect(
          c.read(perfProfilesProvider).requireValue.global.tdpSpptWatts,
          17,
        );

        focus(c, field(PerfField.tdpFpptWatts));
        keys(c)(NavKey.right);
        await pumpEventQueue();
        expect(
          c.read(perfProfilesProvider).requireValue.global.tdpFpptWatts,
          20,
        );
      },
    );
  });

  group('page', () {
    Future<void> pump(WidgetTester tester, ProviderContainer container) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1280, 720);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: LauncherScope(
              theme: LauncherTheme(accent: const Color(0xFF22D3EE)),
              strings: const AppStrings('en'),
              assetsRoot: '',
              child: const Scaffold(body: GameConfigPage()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final category in GameConfigCategory.values) {
      testWidgets('$category draws its rows in the order of the cursor', (
        tester,
      ) async {
        final container = ProviderContainer(
          overrides: gameConfigPreview(
            game: previewMoonlight,
            category: category,
            settings: const Settings(quickMenuComplete: true),
          ),
        );
        addTearDown(container.dispose);
        await pump(tester, container);
        final items = container.read(gameConfigCategoryItemsProvider);
        expect(items, isNotEmpty);
        if (category != GameConfigCategory.summary) {
          expect(
            tester
                .widgetList<GameConfigRowView>(find.byType(GameConfigRowView))
                .map((row) => row.item.id),
            items.map((item) => item.id),
          );
        } else {
          expect(find.text('Restore'), findsNWidgets(items.length - 1));
        }

        // The last row scrolls into view.
        container
            .read(gameConfigNavProvider.notifier)
            .selectRow(items.length - 1);
        await tester.pumpAndSettle();
        final last = category == GameConfigCategory.summary
            ? find.text('Reset all to global profile')
            : find.byType(GameConfigRowView).last;
        expect(tester.getRect(last).bottom, lessThanOrEqualTo(720 - 40));
      });
    }

    testWidgets('opening it reads the machine, without the quick menu', (
      tester,
    ) async {
      var reads = 0;
      final container = ProviderContainer(
        overrides: gameConfigPreview(onRefresh: () => reads++),
      );
      addTearDown(container.dispose);
      await pump(tester, container);
      expect(reads, 1);
    });
  });
}
