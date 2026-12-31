// State behind the captures of the game configuration, close to the mock-ups:
// a machine that can apply everything, a global profile and one game that
// departs from it.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_machine.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/machine_readings.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_provider.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';

CatalogApplication previewGame(String id, String title) =>
    CatalogApplicationAdapter(
      namespace: 'local',
      sourceId: id,
      title: title,
      source: const CatalogSource(kind: CatalogSourceKind.pcGame),
      launchSpec: ApplicationLaunchSpec(executable: id),
    );

final previewMoonlight = previewGame('moonlight', 'Moonlight');

const previewGlobal = GamePerfProfile(
  performanceProfile: 'custom',
  tdpWatts: 15,
  fpsLimit: 60,
  refreshRate: 60,
  cpuBoost: true,
  smtEnabled: true,
  scalingFilter: ScalingFilter.linear,
  perfOverlayLevel: PerfOverlayLevel.off,
);

const previewOverride = GamePerfProfile(
  performanceProfile: 'balanced',
  cpuBoost: false,
  scalingFilter: ScalingFilter.fsr,
  enhancements: {
    'optiscaler_upscaler': 'fsr31',
    'optiscaler_ratio': '1.5',
    'mako': 'on',
    'mako_output': 'x2',
  },
);

/// [game] null is the global scope. [focus] picks the row under the cursor;
/// null leaves it on the categories.
List<Override> gameConfigPreview({
  CatalogApplication? game,
  GameConfigCategory category = GameConfigCategory.performance,
  bool Function(GameConfigItem item)? focus,
  Settings settings = const Settings(),
  GamePerfProfile global = previewGlobal,
  EnhancementGaps missing = const {},
  String language = 'fr',

  /// Called when the page asks for the machine to be read.
  void Function()? onRefresh,
}) => [
  settingsProvider.overrideWithValue(settings),
  stringsProvider.overrideWithValue(AppStrings(language)),
  catalogApplicationsProvider.overrideWithValue([
    previewMoonlight,
    previewGame('balatro', 'Balatro'),
    previewGame('retroarch', 'RetroArch'),
  ]),
  perfProfilesProvider.overrideWith(
    () => _Profiles(
      PerfProfiles(
        global: global,
        apps: {previewMoonlight.id: previewOverride},
      ),
    ),
  ),
  controllerProfilePortProvider.overrideWithValue(const _ControllerPort()),
  controllerProfilesProvider.overrideWith(
    () => _Controllers(
      ControllerProfiles(
        global: ControllerProfile(paddleMappings: const {'RightPaddle1': 'A'}),
        apps: {
          previewMoonlight.id: ControllerProfile(
            targetGamepad: GamepadTarget.ds5,
            gyro: const GyroConfig(mode: GyroMode.native),
            paddleMappings: const {'RightPaddle1': 'R3'},
          ),
        },
      ),
    ),
  ),
  missingEnhancementsProvider.overrideWith(() => _Missing(missing)),
  enhancementPortsProvider.overrideWithValue([
    for (final system in kEnhancements) _DetectedEnhancement(system),
  ]),
  systemTogglesProvider.overrideWith(_Toggles.new),
  machineReadingsProvider.overrideWith(() => _Readings(onRefresh)),
  gameConfigMachineProvider.overrideWithValue(
    const GameConfigMachine(
      screen: (width: 2560, height: 1600),
      read: true,
      quick: QuickSettings(
        profiles: ['low-power', 'balanced', 'performance', 'custom'],
        profile: 'custom',
        tdp: TdpRange(min: 5, max: 30, current: 15),
        gpuClock: GpuClockRange(
          min: 800,
          max: 2700,
          current: 1600,
          manual: false,
        ),
        cpuBoost: true,
        smtEnabled: true,
        cpuCores: CpuCoresRange(min: 2, max: 8, current: 8),
      ),
      display: DisplayPerfState(
        fpsLimit: 60,
        refreshRate: 60,
        scalingFilter: ScalingFilter.linear,
        scalingMode: ScalingMode.auto,
        sharpness: 5,
        allowTearing: false,
        vrs: VrsMode.off,
        screenRates: [60, 90, 120],
      ),
      overlayAvailable: true,
      physicalCores: 8,
      eppOptions: ['balance_performance', 'balance_power', 'power'],
    ),
  ),
  gameConfigNavProvider.overrideWith(() => _Nav(game, category, focus)),
];

class _Nav extends GameConfigNavNotifier {
  _Nav(this.game, this.category, this.focus);

  final CatalogApplication? game;
  final GameConfigCategory category;
  final bool Function(GameConfigItem item)? focus;

  @override
  GameConfigNavState build() {
    final focus = this.focus;
    // The rows are only known once the notifier is built.
    if (focus != null) Future.microtask(() => focusItem(focus));
    return GameConfigNavState(
      mode: game == null ? const GlobalGameConfig() : PerGameConfig(game!),
      categoryIndex: category.index,
    );
  }
}

class _Profiles extends PerfProfilesNotifier {
  _Profiles(this.profiles);

  final PerfProfiles profiles;

  @override
  Future<PerfProfiles> build() {
    state = AsyncData(profiles);
    return Future.value(profiles);
  }
}

class _Controllers extends ControllerProfilesNotifier {
  _Controllers(this.profiles);

  final ControllerProfiles profiles;

  @override
  ControllerProfiles build() => profiles;
}

class _Missing extends MissingEnhancementsNotifier {
  _Missing(this.gaps);

  final EnhancementGaps gaps;

  @override
  ValueMap<String, EnhancementStatus> build() => ValueMap(gaps);
}

class _Toggles extends SystemTogglesNotifier {
  @override
  SystemToggles build() => const SystemToggles(hdr: ToggleReady(on: false));

  @override
  Future<void> refresh() async {}
}

/// Counts the readings of the page instead of doing them.
class _Readings extends MachineReadings {
  _Readings(this.onRefresh);

  final void Function()? onRefresh;

  @override
  Future<void> read(
    Set<MachineReading> what, {
    Map<MachineReading, Future<void>> started = const {},
  }) async {
    if (!setEquals(what, gameConfigReadings)) {
      return super.read(what, started: started);
    }
    onRefresh?.call();
  }
}

class _ControllerPort implements ControllerProfilePort {
  const _ControllerPort();

  @override
  bool get isSupported => true;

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

class _DetectedEnhancement implements EnhancementPort {
  const _DetectedEnhancement(this.system);

  @override
  final Enhancement system;

  @override
  Future<EnhancementStatus> status() async => EnhancementStatus.detected;

  @override
  Future<EnhancementStatus> statusOf(EnhancementOption option) async =>
      EnhancementStatus.detected;

  @override
  Future<String?> obstacle(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  ) async => null;

  @override
  Future<ApplicationLaunchSpec> prepare(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  ) async => spec;

  @override
  Future<void> update(EnhancementValues values) async {}
}
