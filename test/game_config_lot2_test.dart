// Regression tests for Lot 2 Slice 2B fixes in game_config.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_store.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_actions.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_hints.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_machine.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_values.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_profile_applier.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/machine_readings.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_provider.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/hardware_tuning_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/providers/system_toggles_providers.dart';

import 'package:switch_launcher/src/shared/collections/value_collections.dart';

import 'support/game_config_preview.dart';

class _MissingEnhancements extends MissingEnhancementsNotifier {
  _MissingEnhancements(this._gaps);

  final Map<String, EnhancementStatus> _gaps;

  @override
  ValueMap<String, EnhancementStatus> build() => ValueMap(_gaps);
}

class _Config extends ConfigNotifier {
  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: const Settings(quickMenuComplete: true),
    sections: const [],
  );
}

class _RecordingApplier implements PerfProfileApplier {
  _RecordingApplier({this.onApplyHome});

  final Future<List<PerfField>> Function(PerfField field, Object? value)?
  onApplyHome;
  final calls = <(PerfField, Object?)>[];

  @override
  Future<List<PerfField>> applyHomeField(PerfField field, Object? value) async {
    calls.add((field, value));
    return onApplyHome != null
        ? onApplyHome!(field, value)
        : const <PerfField>[];
  }

  @override
  Future<GamePerfProfile> settingsUnderHome() async => GamePerfProfile.empty;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

class _Quick implements QuickSettingsPort {
  @override
  Future<QuickSettings> read() async => const QuickSettings(
    profiles: ['low-power', 'balanced', 'performance', customProfile],
    profile: customProfile,
    tdp: TdpRange(min: 5, max: 30, current: 18),
    gpuClock: GpuClockRange(min: 800, max: 2700, current: 1600, manual: false),
    cpuBoost: true,
    smtEnabled: true,
  );

  @override
  Future<TdpRange?> readTdp() async => (await read()).tdp;

  @override
  Future<void> setPerformanceProfile(String id) async {}

  @override
  Future<void> setTdp(int watts) async {}

  @override
  Future<void> setGpuClock(int? mhz) async {}

  @override
  Future<void> setCpuBoost({required bool enabled}) async {}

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
    allowTearing: false,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

class _HdrToggles implements SystemTogglesPort {
  bool hdr = false;
  final writes = <bool>[];

  @override
  Future<SystemToggleState> read(SystemToggle toggle) async =>
      ToggleReady(on: hdr);

  @override
  Future<void> write(SystemToggle toggle, {required bool on}) async {
    writes.add(on);
    hdr = on;
  }
}

class _GatedControllerStore implements ControllerProfileStore {
  _GatedControllerStore(this.initial, {this.readGate});

  ControllerProfiles initial;
  final Completer<void>? readGate;

  @override
  Future<ControllerProfiles> read() async {
    await readGate?.future;
    return initial;
  }

  @override
  Future<void> write(ControllerProfiles profiles) async {
    initial = profiles;
  }
}

class _GatedControllerPort implements ControllerProfilePort {
  final paddleCalls = <Map<String, String>>[];
  final gyroCalls = <GyroConfig>[];
  Future<void> Function(Map<String, String>)? onPaddle;
  Future<void> Function(GyroConfig)? onGyro;

  @override
  bool get isSupported => true;

  @override
  GyroFallbackCapabilities get gyroCapabilities =>
      const GyroFallbackCapabilities();

  @override
  Future<void> setTargetGamepad(GamepadTarget target) async {}

  @override
  Future<void> setPaddleMappings(Map<String, String> mappings) async {
    paddleCalls.add(Map<String, String>.of(mappings));
    if (onPaddle != null) await onPaddle!(mappings);
  }

  @override
  Future<void> setGyroConfig(GyroConfig config) async {
    gyroCalls.add(config);
    if (onGyro != null) await onGyro!(config);
  }

  @override
  Future<void> setKeyboardNav(bool enabled) async {}
}

void main() {
  final prey = previewGame('prey', 'Prey');

  group('_applyAtHome & write grouping', () {
    Future<(ProviderContainer, _RecordingApplier)> start({
      PerfProfiles profiles = PerfProfiles.empty,
      _RecordingApplier? applier,
    }) async {
      final recorder = applier ?? _RecordingApplier();
      final c = ProviderContainer(
        overrides: [
          configProvider.overrideWith(_Config.new),
          catalogApplicationsProvider.overrideWithValue([prey]),
          enhancementPortsProvider.overrideWithValue(const []),
          perfProfileStoreProvider.overrideWithValue(
            MemoryPerfProfileStore(profiles),
          ),
          perfProfileApplierProvider.overrideWithValue(recorder),
          quickSettingsPortProvider.overrideWithValue(_Quick()),
          displayPerfPortProvider.overrideWithValue(_Display()),
          systemTogglesPortProvider.overrideWithValue(_HdrToggles()),
          quickDelayProvider.overrideWithValue((_) async {}),
        ],
      );
      addTearDown(c.dispose);
      await c.read(configProvider.future);
      await c.read(perfProfilesProvider.future);
      await c.read(cpuFreqRangeProvider.future);
      await c.read(apuPowerCapabilitiesProvider.future);
      await c.read(gpuClockBoundsProvider.future);
      await c.read(machineReadingsProvider.notifier).read(gameConfigReadings);
      c.read(gameConfigNavProvider.notifier).openGlobal();
      return (c, recorder);
    }

    test(
      'preset performanceProfile is not dropped when stale tdpWatts is queued',
      () async {
        final gate = Completer<void>();
        var first = true;
        final applier = _RecordingApplier(
          onApplyHome: (field, value) async {
            if (first) {
              first = false;
              await gate.future;
            }
            return const [];
          },
        );
        final (c, _) = await start(
          profiles: const PerfProfiles(
            global: GamePerfProfile(
              performanceProfile: customProfile,
              tdpWatts: 15,
            ),
          ),
          applier: applier,
        );
        final actions = c.read(gameConfigActionsProvider);

        // Start a TDP write that blocks in applyHomeField.
        final tdpWrite = actions.setValue(
          GameConfigPerfItem(field: PerfField.tdpWatts),
          20,
        );
        await pumpEventQueue();

        // While it is in flight, queue another TDP value and then switch to a
        // preset profile ('balanced'). Both share the performanceProfile group.
        final queuedTdp = actions.setValue(
          GameConfigPerfItem(field: PerfField.tdpWatts),
          22,
        );
        await pumpEventQueue();
        final presetWrite = actions.setValue(
          GameConfigPerfItem(field: PerfField.performanceProfile),
          'balanced',
        );
        await pumpEventQueue();

        gate.complete();
        await Future.wait([tdpWrite, queuedTdp, presetWrite]);
        await pumpEventQueue();

        // The second hardware write must apply performanceProfile: 'balanced'
        // and drop the stale queued tdpWatts: 22.
        expect(applier.calls, [
          (PerfField.tdpWatts, 20),
          (PerfField.performanceProfile, 'balanced'),
        ]);
      },
    );

    test(
      'coupled TDP fields (tdpBoostCapped, tdpSpptWatts, tdpFpptWatts) serialize with performanceProfile',
      () async {
        final gate = Completer<void>();
        var first = true;
        final applier = _RecordingApplier(
          onApplyHome: (field, value) async {
            if (first) {
              first = false;
              await gate.future;
            }
            return const [];
          },
        );
        final (c, _) = await start(applier: applier);
        final actions = c.read(gameConfigActionsProvider);

        final f1 = actions.setValue(
          GameConfigPerfItem(field: PerfField.tdpSpptWatts),
          18,
        );
        await pumpEventQueue();
        final f2 = actions.setValue(
          GameConfigPerfItem(field: PerfField.tdpFpptWatts),
          22,
        );
        await pumpEventQueue();
        final f3 = actions.setValue(
          GameConfigPerfItem(field: PerfField.tdpBoostCapped),
          true,
        );
        await pumpEventQueue();

        // Only the first write started before the gate opened.
        expect(applier.calls, [(PerfField.tdpSpptWatts, 18)]);

        gate.complete();
        await Future.wait([f1, f2, f3]);
        await pumpEventQueue();

        // Queued coupled fields merged into the single follow-up write.
        expect(applier.calls, [
          (PerfField.tdpSpptWatts, 18),
          (PerfField.tdpFpptWatts, 22),
          (PerfField.tdpBoostCapped, true),
        ]);
      },
    );

    test(
      'custom performanceProfile with tdpWatts collapses to tdpWatts at home',
      () async {
        final (c, applier) = await start(
          profiles: const PerfProfiles(
            global: GamePerfProfile(
              performanceProfile: 'balanced',
              tdpWatts: 15,
            ),
          ),
        );
        await c
            .read(gameConfigActionsProvider)
            .setValue(GameConfigPerfItem(field: PerfField.tdpWatts), 18);
        await pumpEventQueue();

        expect(applier.calls, [(PerfField.tdpWatts, 18)]);
      },
    );
  });

  group('_setPaddle / _setGyro rollback', () {
    test(
      'waits for controllers.loaded() and ignores stale rollback after newer edit',
      () async {
        final readGate = Completer<void>();
        final writeGate = Completer<void>();
        var firstPaddle = true;
        final store = _GatedControllerStore(
          ControllerProfiles(
            global: ControllerProfile(
              paddleMappings: const {'LeftPaddle1': 'South'},
              gyro: const GyroConfig(mode: GyroMode.asMouse),
            ),
          ),
          readGate: readGate,
        );
        final port = _GatedControllerPort()
          ..onPaddle = (mappings) async {
            if (firstPaddle) {
              firstPaddle = false;
              await writeGate.future;
              throw StateError('hardware refused');
            }
          };

        final c = ProviderContainer(
          overrides: [
            configProvider.overrideWith(_Config.new),
            controllerProfileStoreProvider.overrideWithValue(store),
            controllerProfilePortProvider.overrideWithValue(port),
          ],
        );
        addTearDown(c.dispose);
        await c.read(configProvider.future);
        c.read(controllerProfileSyncProvider);
        c.read(gameConfigNavProvider.notifier).openGlobal();

        final actions = c.read(gameConfigActionsProvider);
        final edit1 = actions.setValue(
          GameConfigPaddleItem(paddle: 'LeftPaddle1'),
          'East',
        );
        await pumpEventQueue();
        // Still blocked on loaded(), so no hardware write yet.
        expect(port.paddleCalls, isEmpty);

        readGate.complete();
        await pumpEventQueue();
        expect(port.paddleCalls, hasLength(1));

        // Second edit wins while the first hardware write is suspended.
        final edit2 = actions.setValue(
          GameConfigPaddleItem(paddle: 'LeftPaddle1'),
          'West',
        );
        await pumpEventQueue();

        // First write fails: must NOT roll back 'West' to 'South'.
        writeGate.complete();
        await Future.wait([edit1, edit2]);
        await pumpEventQueue();

        expect(
          c
              .read(controllerProfilesProvider)
              .global
              .paddleMappings['LeftPaddle1'],
          'West',
        );
      },
    );

    test('rolls back gyro when failed write is still stored', () async {
      final store = _GatedControllerStore(
        ControllerProfiles(
          global: ControllerProfile(
            gyro: const GyroConfig(mode: GyroMode.asMouse),
          ),
        ),
      );
      final port = _GatedControllerPort()
        ..onGyro = (_) async => throw StateError('gyro refused');

      final c = ProviderContainer(
        overrides: [
          configProvider.overrideWith(_Config.new),
          controllerProfileStoreProvider.overrideWithValue(store),
          controllerProfilePortProvider.overrideWithValue(port),
        ],
      );
      addTearDown(c.dispose);
      await c.read(configProvider.future);
      await c.read(controllerProfilesProvider.notifier).loaded();
      c.read(controllerProfileSyncProvider);
      c.read(gameConfigNavProvider.notifier).openGlobal();

      await c
          .read(gameConfigActionsProvider)
          .setValue(const GameConfigGyroSensitivityItem(), 150);
      await pumpEventQueue();

      expect(
        c.read(controllerProfilesProvider).global.gyro?.sensitivityPercent,
        100,
      );
    });
  });

  group('hardware bounds & initialChoiceFromAuto', () {
    test(
      'uses effective sPPT/fPPT bounds and applies cross-field constraints',
      () {
        const machine = GameConfigMachine(
          read: true,
          quick: QuickSettings(
            profiles: [customProfile],
            tdp: TdpRange(min: 5, max: 35, current: 15),
          ),
          apuPower: ApuPowerCapabilities(
            supportsSppt: true,
            supportsFppt: true,
            maxWatts: 40,
            minSplWatts: 5,
            maxSplWatts: 30,
            minSpptWatts: 8,
            maxSpptWatts: 32,
            minFpptWatts: 10,
            maxFpptWatts: 36,
          ),
          gpuClockBounds: GpuClockBounds(minMhz: 800, maxMhz: 2700),
        );

        final sppt = perfFieldChoices(
          PerfField.tdpSpptWatts,
          machine: machine,
          currentSplWatts: 15,
        );
        expect(sppt.first, isNull);
        expect(sppt.nonNulls.first, 15);
        expect(sppt.nonNulls.last, 32);

        // Saved value below currentSplWatts stays present in sorted order.
        final spptSaved = perfFieldChoices(
          PerfField.tdpSpptWatts,
          machine: machine,
          current: 12,
          currentSplWatts: 15,
        );
        expect(spptSaved, contains(12));
        expect(spptSaved.first, 12);

        final fppt = perfFieldChoices(
          PerfField.tdpFpptWatts,
          machine: machine,
          currentSpptWatts: 20,
        );
        expect(fppt.nonNulls.first, 20);
        expect(fppt.nonNulls.last, 36);

        final fpptNoConstraint = perfFieldChoices(
          PerfField.tdpFpptWatts,
          machine: machine,
        );
        expect(fpptNoConstraint.nonNulls.first, 10);
        expect(fpptNoConstraint.nonNulls.last, 36);

        final gpuMin = perfFieldChoices(
          PerfField.gpuClockMinMhz,
          machine: machine,
          isGlobal: true,
          currentGpuMaxMhz: 1100,
        );
        expect(gpuMin, [null, 800, 900, 1000, 1100]);

        final autoTdpMin = perfFieldChoices(
          PerfField.autoTdpMinWatts,
          machine: machine,
          currentTdpWatts: 12,
        );
        expect(autoTdpMin, [null, 5, 6, 7, 8, 9, 10, 11, 12]);
      },
    );

    test(
      'initialChoiceFromAuto picks currentSplWatts (or 15 W) for tdpWatts',
      () {
        final choices = [null, for (var w = 5; w <= 30; w++) w];
        expect(
          initialChoiceFromAuto(
            PerfField.tdpWatts,
            choices: choices,
            currentSplWatts: 18,
          ),
          18,
        );
        expect(initialChoiceFromAuto(PerfField.tdpWatts, choices: choices), 15);
        expect(
          initialChoiceFromAuto(
            PerfField.tdpWatts,
            choices: const [null, 8, 12, 20],
            currentSplWatts: 14,
          ),
          12,
        );
      },
    );
  });

  group('unified switch polarity & HDR', () {
    test('all boolean perf switches use [false, true]', () {
      const machine = GameConfigMachine(read: true);
      for (final field in const [
        PerfField.cpuBoost,
        PerfField.smtEnabled,
        PerfField.allowTearing,
        PerfField.tdpBoostCapped,
        PerfField.autoTdpEnabled,
      ]) {
        expect(perfFieldChoices(field, machine: machine, current: false), [
          false,
          true,
        ], reason: '$field should step false -> true on right arrow');
      }
    });

    test(
      'HDR supports left/right arrows, A toggle, and idempotent bool setValue',
      () async {
        final toggles = _HdrToggles();
        final c = ProviderContainer(
          overrides: [
            configProvider.overrideWith(_Config.new),
            catalogApplicationsProvider.overrideWithValue([prey]),
            enhancementPortsProvider.overrideWithValue(const []),
            perfProfileStoreProvider.overrideWithValue(
              MemoryPerfProfileStore(),
            ),
            quickSettingsPortProvider.overrideWithValue(_Quick()),
            displayPerfPortProvider.overrideWithValue(_Display()),
            systemTogglesPortProvider.overrideWithValue(toggles),
            quickDelayProvider.overrideWithValue((_) async {}),
          ],
        );
        addTearDown(c.dispose);
        await c.read(configProvider.future);
        await c.read(systemTogglesProvider.notifier).refresh();
        c.read(shellControllerProvider.notifier).openGameConfig(game: prey);
        c.read(gameConfigNavProvider.notifier).openGlobal();
        c
            .read(gameConfigNavProvider.notifier)
            .focusItem((item) => item is GameConfigHdrItem);

        final row = c
            .read(gameConfigValuesProvider)
            .rowOf(const GameConfigHdrItem());
        expect(row.choices, [false, true]);

        final press = c.read(shellControllerProvider.notifier).navigate;
        // Right arrow turns ON.
        press(NavKey.right);
        await pumpEventQueue();
        expect(toggles.hdr, isTrue);

        // Setting true when already true does NOT flip it off.
        await c
            .read(gameConfigActionsProvider)
            .setValue(const GameConfigHdrItem(), true);
        await pumpEventQueue();
        expect(toggles.hdr, isTrue);

        // Left arrow turns OFF.
        press(NavKey.left);
        await pumpEventQueue();
        expect(toggles.hdr, isFalse);

        // A toggles ON.
        press(NavKey.a);
        await pumpEventQueue();
        expect(toggles.hdr, isTrue);
      },
    );
  });

  group('overrides accuracy & i18n', () {
    test('GyroMode.off is translated and RightPaddle3 has label', () {
      expect(
        gameConfigGyroModeLabel(const AppStrings('fr'), GyroMode.off),
        'Non',
      );
      expect(
        gameConfigGyroModeLabel(const AppStrings('en'), GyroMode.off),
        'Off',
      );
      expect(
        GameConfigPaddleItem(paddle: 'RightPaddle3').label,
        'Right paddle 3',
      );
    });

    test(
      'gyro sensitivity-only override does not mark Gyro mode as overridden',
      () {
        const globalGyro = GyroConfig(mode: GyroMode.asMouse);
        const ownGyro = GyroConfig(
          mode: GyroMode.asMouse,
          sensitivityPercent: 150,
        );
        final globalController = ControllerProfile(gyro: globalGyro);
        final ownController = ControllerProfile(gyro: ownGyro);

        final values = GameConfigValues(
          game: prey,
          perf: PerfProfiles.empty,
          controllers: ControllerProfiles(
            global: globalController,
            apps: {prey.id: ownController},
          ),
          globalTarget: GamepadTarget.xb360,
          gyroCapabilities: const GyroFallbackCapabilities(),
          missing: const {},
          obstacles: const {},
          machine: const GameConfigMachine(),
          hdr: const ToggleUnknown(),
          pins: const [],
          strings: const AppStrings('en'),
        );
        expect(
          values.rowOf(const GameConfigGyroModeItem()).overridden,
          isFalse,
        );
        expect(
          values.rowOf(const GameConfigGyroSensitivityItem()).overridden,
          isTrue,
        );

        final summary = buildGameConfigOverrides(
          gameOverride: null,
          controllerOverride: ownController,
          globalController: globalController,
          strings: const AppStrings('en'),
        );
        expect(summary.map((e) => e.label), ['Gyro sensitivity']);
      },
    );

    test(
      'gpuClockMinMhz alone marks GameConfigGpuManualItem overridden and globalText shows concrete values',
      () {
        final values = GameConfigValues(
          game: prey,
          perf: PerfProfiles(
            global: const GamePerfProfile(gpuClockMhz: 1600, vramLimitMb: 6144),
            apps: {prey.id: const GamePerfProfile(gpuClockMinMhz: 1000)},
          ),
          controllers: ControllerProfiles.empty,
          globalTarget: GamepadTarget.xb360,
          gyroCapabilities: const GyroFallbackCapabilities(),
          missing: const {},
          obstacles: const {},
          machine: const GameConfigMachine(read: true),
          hdr: const ToggleUnknown(),
          pins: const [],
          strings: const AppStrings('en'),
        );

        final gpuRow = values.rowOf(const GameConfigGpuManualItem());
        expect(gpuRow.overridden, isTrue);
        expect(gpuRow.globalText, '1600 MHz');

        final vramRow = values.rowOf(const GameConfigVramManualItem());
        expect(vramRow.globalText, '6 GB');
      },
    );
  });

  group('hints', () {
    test('scope area shows Choose the profile and A Select', () {
      final c = ProviderContainer(
        overrides: [
          configProvider.overrideWith(_Config.new),
          enhancementPortsProvider.overrideWithValue(const []),
        ],
      );
      addTearDown(c.dispose);
      c.read(gameConfigNavProvider.notifier)
        ..openGlobal()
        ..focusArea(GameConfigArea.scope);

      final hints = c.read(gameConfigHintsProvider);
      expect(hints, contains((button: 'A', label: 'Select')));
      expect(hints.any((h) => h.label == 'Choose the profile'), isTrue);
    });

    test('missing GameConfigEnhancementItem shows A Help', () {
      final c = ProviderContainer(
        overrides: [
          configProvider.overrideWith(_Config.new),
          enhancementPortsProvider.overrideWithValue(const []),
          missingEnhancementsProvider.overrideWith(
            () => _MissingEnhancements({
              makoFlatpak.key: EnhancementStatus.notInstalled,
            }),
          ),
        ],
      );
      addTearDown(c.dispose);
      c.read(gameConfigNavProvider.notifier)
        ..openGlobal()
        ..selectCategory(
          GameConfigCategory.values.indexOf(GameConfigCategory.graphics),
        );
      final focused = c
          .read(gameConfigNavProvider.notifier)
          .focusItem(
            (item) =>
                item is GameConfigEnhancementItem &&
                identical(item.option, makoFlatpak),
          );
      expect(focused, greaterThanOrEqualTo(0));

      final hints = c.read(gameConfigHintsProvider);
      expect(hints, contains((button: 'A', label: 'Help')));
    });
  });
}
