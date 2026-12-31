// Regression tests for Lot 1 Slice A fixes in game_config.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_store.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_actions.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_machine.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/game_config/presentation/game_config_container.dart';
import 'package:switch_launcher/src/features/help/help_bubble.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_profile_applier.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/machine_readings.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_controller_port.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_snapshot.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/hardware_tuning_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/providers/system_toggles_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

import 'support/game_config_preview.dart';

class _Config extends ConfigNotifier {
  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: const Settings(quickMenuComplete: true),
    sections: const [],
  );
}

class _MutableControllerPort implements ControllerProfilePort {
  _MutableControllerPort({required this.supported});

  bool supported;

  @override
  bool get isSupported => supported;

  @override
  GyroFallbackCapabilities get gyroCapabilities =>
      const GyroFallbackCapabilities();

  @override
  Future<void> setTargetGamepad(GamepadTarget target) async {}

  @override
  Future<void> setPaddleMappings(Map<String, String> mappings) async {}

  @override
  Future<void> setGyroConfig(GyroConfig config) async {}

  @override
  Future<void> setKeyboardNav(bool enabled) async {}
}

class _ObstacleEnhancementPort implements EnhancementPort {
  _ObstacleEnhancementPort({this.obstacleOf});

  final Future<String?> Function(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  )?
  obstacleOf;

  int calls = 0;

  @override
  Enhancement get system => mako;

  @override
  Future<EnhancementStatus> status() async => EnhancementStatus.detected;

  @override
  Future<EnhancementStatus> statusOf(EnhancementOption option) async =>
      EnhancementStatus.detected;

  @override
  Future<String?> obstacle(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  ) async {
    calls++;
    if (obstacleOf != null) return obstacleOf!(spec, values);
    return values[makoOutput] == 'x4' ? 'blocked-when-x4' : 'blocked-when-x2';
  }

  @override
  Future<ApplicationLaunchSpec> prepare(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  ) async => spec;

  @override
  Future<void> update(EnhancementValues values) async {}
}

class _GatedPerfProfileStore implements PerfProfileStore {
  _GatedPerfProfileStore(this._initial, {this.writeGate});

  PerfProfiles _initial;
  final Completer<void>? writeGate;

  PerfProfiles get profiles => _initial;

  @override
  Future<PerfProfiles> read() async => _initial;

  @override
  Future<void> write(PerfProfiles profiles) async {
    await writeGate?.future;
    _initial = profiles;
  }
}

class _FakeRunningController implements LifecycleControllerPort {
  _FakeRunningController(this.appId);

  final String appId;

  @override
  LifecycleSnapshot get snapshot => FollowedSession(
    state: LifecycleState.running,
    applicationId: appId,
    title: appId,
    guideState: GuideSessionState.open,
  );

  @override
  bool get hasActive => true;

  @override
  GuideSessionState get guideState => GuideSessionState.open;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

class _GatedPerfApplier implements PerfProfileApplier {
  _GatedPerfApplier({this.onReapply});

  final Future<List<PerfField>> Function(
    String appId, {
    Set<PerfField>? fields,
    bool manualOverride,
  })?
  onReapply;

  @override
  Future<List<PerfField>> reapply(
    String appId, {
    Set<PerfField>? fields,
    bool manualOverride = false,
  }) => onReapply != null
      ? onReapply!(appId, fields: fields, manualOverride: manualOverride)
      : Future.value(const []);

  @override
  Future<GamePerfProfile> settingsUnderHome() async => GamePerfProfile.empty;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

class _Quick implements QuickSettingsPort {
  @override
  Future<QuickSettings> read() async => const QuickSettings(
    profiles: ['low-power', 'balanced', 'performance', 'custom'],
    profile: 'balanced',
    gpuClock: GpuClockRange(min: 800, max: 2700, current: 1600, manual: false),
    cpuBoost: true,
  );

  @override
  Future<TdpRange?> readTdp() async => null;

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
  );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

class _Toggles implements SystemTogglesPort {
  @override
  Future<SystemToggleState> read(SystemToggle toggle) async =>
      const ToggleReady(on: false);

  @override
  Future<void> write(SystemToggle toggle, {required bool on}) async {}
}

void main() {
  final prey = previewGame('prey', 'Prey');

  group('GameConfigContainer UI & lifecycle', () {
    Future<void> pumpContainer(
      WidgetTester tester,
      ProviderContainer container, {
      required bool mounted,
    }) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1280, 720);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: mounted
                ? const GameConfigContainer()
                : const SizedBox.shrink(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('pressing + renders HelpBubble and B dismisses it', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          ...gameConfigPreview(
            game: prey,
            focus: (item) =>
                item is GameConfigPerfItem && item.field == PerfField.cpuBoost,
          ),
          quickDelayProvider.overrideWithValue((_) async {}),
        ],
      );
      addTearDown(container.dispose);
      await pumpContainer(tester, container, mounted: true);

      expect(find.byType(HelpBubble), findsOneWidget);
      expect(find.byKey(const ValueKey('help-bubble')), findsNothing);

      final shell = container.read(shellControllerProvider.notifier);
      shell.openGameConfig(game: prey);
      container
          .read(gameConfigNavProvider.notifier)
          .focusItem(
            (item) =>
                item is GameConfigPerfItem && item.field == PerfField.cpuBoost,
          );
      await tester.pumpAndSettle();

      shell.navigate(NavKey.plus);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('help-bubble')), findsOneWidget);

      shell.navigate(NavKey.b);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('help-bubble')), findsNothing);
    });

    testWidgets('unmount and remount triggers no setState-during-build error', (
      tester,
    ) async {
      final errors = <FlutterErrorDetails>[];
      final previous = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = previous);

      final container = ProviderContainer(
        overrides: gameConfigPreview(game: prey),
      );
      addTearDown(container.dispose);

      await pumpContainer(tester, container, mounted: true);
      expect(errors, isEmpty);

      await pumpContainer(tester, container, mounted: false);
      expect(errors, isEmpty);

      await pumpContainer(tester, container, mounted: true);
      expect(errors, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  group('GameConfigNavNotifier empty items guard', () {
    test(
      'up() and pageUp() return false without throwing when active items are empty',
      () {
        final port = _MutableControllerPort(supported: true);
        final container = ProviderContainer(
          overrides: [
            controllerProfilePortProvider.overrideWithValue(port),
            enhancementPortsProvider.overrideWithValue(const []),
          ],
        );
        addTearDown(container.dispose);

        final nav = container.read(gameConfigNavProvider.notifier);
        nav.openGlobal();
        expect(
          nav.selectCategory(
            GameConfigCategory.values.indexOf(GameConfigCategory.controller),
          ),
          isTrue,
        );
        expect(nav.enterContent(), isTrue);
        expect(container.read(gameConfigCategoryItemsProvider), isNotEmpty);

        // Now controller profile support disappears, making the active category
        // items empty while area is still content.
        port.supported = false;
        expect(nav.up(), isFalse);
        expect(nav.pageUp(), isFalse);
      },
    );
  });

  group('gameConfigObstaclesProvider async & reactivity', () {
    test(
      'reacts to enhancement changes and watches dependencies before await',
      () async {
        final port = _ObstacleEnhancementPort();
        final store = MemoryPerfProfileStore(
          PerfProfiles(
            apps: {
              prey.id: const GamePerfProfile(
                enhancements: {'mako': 'on', 'mako_output': 'x2'},
              ),
            },
          ),
        );
        final container = ProviderContainer(
          overrides: [
            configProvider.overrideWith(_Config.new),
            perfProfileStoreProvider.overrideWithValue(store),
            enhancementPortsProvider.overrideWithValue([port]),
            controllerProfilePortProvider.overrideWithValue(
              _MutableControllerPort(supported: false),
            ),
          ],
        );
        addTearDown(container.dispose);
        final sub = container.listen(
          gameConfigObstaclesProvider(prey),
          (_, _) {},
        );
        addTearDown(sub.close);

        // Read before perfProfilesProvider finishes loading.
        final initial = await container.read(
          gameConfigObstaclesProvider(prey).future,
        );
        expect(initial[makoOutput.key], 'blocked-when-x2');

        // Updating the game's enhancement invalidates and recomputes obstacles.
        await container
            .read(perfProfilesProvider.notifier)
            .setGameEnhancement(prey.id, makoOutput.key, 'x4');
        final updated = await container.read(
          gameConfigObstaclesProvider(prey).future,
        );
        expect(updated[makoOutput.key], 'blocked-when-x4');
      },
    );

    test(
      'disposing container mid-obstacle computation completes cleanly',
      () async {
        final gate = Completer<void>();
        final port = _ObstacleEnhancementPort(
          obstacleOf: (_, _) async {
            await gate.future;
            return 'late-reason';
          },
        );
        final container = ProviderContainer(
          overrides: [
            configProvider.overrideWith(_Config.new),
            perfProfileStoreProvider.overrideWithValue(
              MemoryPerfProfileStore(),
            ),
            enhancementPortsProvider.overrideWithValue([port]),
            controllerProfilePortProvider.overrideWithValue(
              _MutableControllerPort(supported: false),
            ),
          ],
        );
        await container.read(perfProfilesProvider.future);

        final future = container.read(gameConfigObstaclesProvider(prey).future);
        await pumpEventQueue();
        container.dispose();
        gate.complete();
        // Should not throw any disposed-Ref error.
        try {
          await future;
        } on StateError {
          // Riverpod may cancel disposed autoDispose futures; anything about
          // using Ref after dispose would fail below.
        }
        await pumpEventQueue();
      },
    );
  });

  group('GameConfigActions.resetAll()', () {
    Future<ProviderContainer> start({
      required PerfProfileStore perfStore,
      ControllerProfileStore? controllerStore,
      PerfProfileApplier? applier,
      LifecycleControllerPort? controller,
    }) async {
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(_Config.new),
          catalogApplicationsProvider.overrideWithValue([prey]),
          enhancementPortsProvider.overrideWithValue(const []),
          perfProfileStoreProvider.overrideWithValue(perfStore),
          controllerProfileStoreProvider.overrideWithValue(
            controllerStore ?? MemoryControllerProfileStore(),
          ),
          quickSettingsPortProvider.overrideWithValue(_Quick()),
          displayPerfPortProvider.overrideWithValue(_Display()),
          systemTogglesPortProvider.overrideWithValue(_Toggles()),
          controllerProfilePortProvider.overrideWithValue(
            _MutableControllerPort(supported: true),
          ),
          quickDelayProvider.overrideWithValue((_) async {}),
          if (applier != null)
            perfProfileApplierProvider.overrideWithValue(applier),
          if (controller != null)
            appControllerProvider.overrideWithValue(controller),
        ],
      );
      await container.read(configProvider.future);
      await container.read(perfProfilesProvider.future);
      await container.read(controllerProfilesProvider.notifier).loaded();
      await container.read(cpuFreqRangeProvider.future);
      await container.read(apuPowerCapabilitiesProvider.future);
      await container.read(gpuClockBoundsProvider.future);
      await container
          .read(machineReadingsProvider.notifier)
          .read(gameConfigReadings);
      container.read(gameConfigNavProvider.notifier).openForGame(prey);
      return container;
    }

    test(
      'preserves customRunner and customEnv while clearing overrides',
      () async {
        final perfStore = MemoryPerfProfileStore(
          PerfProfiles(
            apps: {
              prey.id: const GamePerfProfile(
                cpuBoost: false,
                gpuClockMhz: 1200,
                enhancements: {'mako': 'on'},
                customRunner: 'umu-run',
                customEnv: {'PROTON_LOG': '1'},
              ),
            },
          ),
        );
        final controllerStore = MemoryControllerProfileStore(
          ControllerProfiles(
            apps: {
              prey.id: ControllerProfile(
                targetGamepad: GamepadTarget.ds5,
                paddleMappings: const {'LeftPaddle1': 'South'},
              ),
            },
          ),
        );
        final container = await start(
          perfStore: perfStore,
          controllerStore: controllerStore,
        );
        addTearDown(container.dispose);

        await container.read(gameConfigActionsProvider).resetAll();

        final own = perfStore.profiles.apps[prey.id];
        expect(own, isNotNull);
        expect(own!.isEmpty, isTrue);
        expect(own.enhancements, isEmpty);
        expect(own.customRunner, 'umu-run');
        expect(own.customEnv, {'PROTON_LOG': '1'});
        expect(own.hasLaunchOverrides, isTrue);
        expect(controllerStore.profiles.apps, isEmpty);
      },
    );

    test(
      'removes apps[gameId] completely when there are no launch overrides',
      () async {
        final perfStore = MemoryPerfProfileStore(
          PerfProfiles(apps: {prey.id: const GamePerfProfile(cpuBoost: false)}),
        );
        final container = await start(perfStore: perfStore);
        addTearDown(container.dispose);

        await container.read(gameConfigActionsProvider).resetAll();
        expect(perfStore.profiles.apps, isEmpty);
      },
    );

    test(
      'in-flight edit failure rollback cannot resurrect reset overrides',
      () async {
        final perfStore = MemoryPerfProfileStore(
          PerfProfiles(apps: {prey.id: const GamePerfProfile(cpuBoost: true)}),
        );
        final editGate = Completer<void>();
        var reapplyCalls = 0;
        final applier = _GatedPerfApplier(
          onReapply: (appId, {fields, manualOverride = false}) async {
            reapplyCalls++;
            if (reapplyCalls == 1) {
              // First call is the edit to cpuBoost: wait, then fail.
              await editGate.future;
              return const [PerfField.cpuBoost];
            }
            // Second call is resetAll's reapply.
            return const [];
          },
        );
        final container = await start(
          perfStore: perfStore,
          applier: applier,
          controller: _FakeRunningController(prey.id),
        );
        addTearDown(container.dispose);

        final actions = container.read(gameConfigActionsProvider);
        final pendingEdit = actions.setValue(
          GameConfigPerfItem(field: PerfField.cpuBoost),
          false,
        );
        await pumpEventQueue();
        expect(reapplyCalls, 1);

        // Reset while the edit is suspended in reapply.
        await actions.resetAll();
        expect(reapplyCalls, 2);
        expect(perfStore.profiles.apps, isEmpty);

        // Now the stale edit fails: rollback must be ignored.
        editGate.complete();
        await pendingEdit;
        await pumpEventQueue();

        expect(perfStore.profiles.apps, isEmpty);
        expect(container.read(toastProvider), isNull);
      },
    );

    test('container disposal mid-resetAll completes without error', () async {
      final writeGate = Completer<void>();
      final perfStore = _GatedPerfProfileStore(
        PerfProfiles(apps: {prey.id: const GamePerfProfile(cpuBoost: false)}),
        writeGate: writeGate,
      );
      final container = await start(perfStore: perfStore);

      final resetFuture = container.read(gameConfigActionsProvider).resetAll();
      await pumpEventQueue();
      container.dispose();
      writeGate.complete();
      await resetFuture;
      await pumpEventQueue();
    });
  });
}
