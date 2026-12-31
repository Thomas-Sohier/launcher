// What every row of the game configuration shows and offers: one source for
// the page and for the actions of the pad and the finger.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/features/enhancements/models/graphics_status.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_machine.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/game_resolution/game_resolution_port.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_settings.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_provider.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';

/// One row, ready to be drawn. Texts are translated.
@immutable
class GameConfigRow {
  const GameConfigRow({
    this.value,
    this.choices = const [],
    this.labels = const [],
    this.text = '',
    this.globalText = '',
    this.overridden = false,
    this.disabledReason,
    this.pinnable = false,
    this.pinned = false,
  });

  /// The value in force; null when nothing is chosen and it is not known.
  final Object? value;

  /// Values the row steps through; empty for a row that is a command.
  final List<Object?> choices;

  /// One per choice.
  final List<String> labels;
  final String text;

  /// What the global profile says.
  final String globalText;

  /// The game has its own value.
  final bool overridden;

  /// Why the row cannot be changed; null when it can.
  final String? disabledReason;

  /// The option can go to the quick menu.
  final bool pinnable;
  final bool pinned;

  bool get enabled => disabledReason == null;
  bool get isOn => value == true || value == 'on';

  @override
  bool operator ==(Object other) =>
      other is GameConfigRow &&
      other.value == value &&
      listEquals(other.choices, choices) &&
      listEquals(other.labels, labels) &&
      other.text == text &&
      other.globalText == globalText &&
      other.overridden == overridden &&
      other.disabledReason == disabledReason &&
      other.pinnable == pinnable &&
      other.pinned == pinned;

  @override
  int get hashCode => Object.hash(
    value,
    Object.hashAll(choices),
    Object.hashAll(labels),
    text,
    globalText,
    overridden,
    disabledReason,
    pinnable,
    pinned,
  );
}

/// Everything the rows of the current scope are computed from.
final gameConfigValuesProvider = Provider<GameConfigValues>((ref) {
  final game = ref.watch(gameConfigNavProvider.select((n) => n.mode.game));
  return GameConfigValues(
    game: game,
    perf: ref.watch(perfProfilesProvider).value ?? PerfProfiles.empty,
    controllers: ref.watch(controllerProfilesProvider),
    globalTarget: ref.watch(globalTargetGamepadProvider),
    gyroCapabilities: ref.watch(controllerProfilePortProvider).gyroCapabilities,
    missing: ref.watch(missingEnhancementsProvider),
    obstacles: game == null
        ? const {}
        : ref.watch(gameConfigObstaclesProvider(game)).value ?? const {},
    machine: ref.watch(gameConfigMachineProvider),
    hdr: ref.watch(systemTogglesProvider.select((t) => t.hdr)),
    pins: ref.watch(settingsProvider.select((s) => s.quickPins)),
    strings: ref.watch(stringsProvider),
  );
});

@immutable
class GameConfigValues {
  const GameConfigValues({
    required this.game,
    required this.perf,
    required this.controllers,
    required this.globalTarget,
    required this.gyroCapabilities,
    required this.missing,
    required this.obstacles,
    required this.machine,
    required this.hdr,
    required this.pins,
    required this.strings,
  });

  final CatalogApplication? game;
  final PerfProfiles perf;
  final ControllerProfiles controllers;
  final GamepadTarget globalTarget;
  final GyroFallbackCapabilities gyroCapabilities;
  final EnhancementGaps missing;
  final Map<String, String> obstacles;
  final GameConfigMachine machine;
  final SystemToggleState hdr;
  final List<String> pins;
  final AppStrings strings;

  bool get isGlobal => game == null;

  /// What the game sets itself; null in the global scope.
  GamePerfProfile? get ownPerf => switch (perf.apps[game?.id]) {
    final own? when own.enabled => own,
    _ => null,
  };

  GamePerfProfile get effectivePerf => switch (game) {
    final game? => perf.effectiveFor(game.id),
    null => perf.activeGlobal,
  };

  EnhancementValues get enhancements =>
      EnhancementValues(effectivePerf.enhancements);

  ControllerProfile get ownController => controllers.of(game?.id);
  GyroConfig get gyro => controllers.gyroFor(game?.id);
  GyroConfig get globalGyro => controllers.global.gyro ?? GyroConfig.off;

  List<String> get warnings => graphicsWarnings(
    // Nothing saved: the filter in force, as the quick menu reads it.
    filter: effectivePerf.scalingFilter ?? machine.display.scalingFilter,
    values: enhancements,
    missing: missing,
  );

  GameConfigRow rowOf(GameConfigItem item) => switch (item) {
    GameConfigPerfItem(:final field) => _perf(field),
    GameConfigGpuManualItem() => _gpuManual(),
    GameConfigVramManualItem() => _vramManual(),
    GameConfigHdrItem() => GameConfigRow(
      value: switch (hdr) {
        ToggleReady(:final on) => on,
        _ => null,
      },
      choices: const [false, true],
      labels: [strings.switchState(on: false), strings.switchState(on: true)],
      disabledReason: switch (hdr) {
        _ when !isGlobal => strings.text(
          'Global setting: change it in the global profile',
        ),
        ToggleUnavailable() => strings.text(hdrUnavailableReason),
        _ => null,
      },
    ),
    GameConfigEnhancementItem(:final option) => _option(option),
    GameConfigEnhancementStatusItem(:final status) => GameConfigRow(
      text: strings.text(status.label),
    ),
    GameConfigControllerTargetItem() => _row(
      GamepadTarget.values,
      ownController.targetGamepad ?? globalTarget,
      globalTarget,
      overridden: !isGlobal && ownController.targetGamepad != null,
      label: gamepadTargetChoiceLabel,
      globalLabel: gamepadTargetLabel,
    ),
    GameConfigKeyboardNavItem() => _row(
      const [false, true],
      controllers.keyboardNavFor(game?.id),
      controllers.global.keyboardNav ?? false,
      overridden: !isGlobal && ownController.keyboardNav != null,
      label: (on) => strings.switchState(on: on),
    ),
    GameConfigGyroModeItem() => _row(
      GyroMode.values,
      gyro.mode,
      globalGyro.mode,
      overridden: _ownGyro && gyro.mode != globalGyro.mode,
      label: (mode) => gameConfigGyroModeLabel(strings, mode),
    ),
    GameConfigGyroActivationItem() => _row(
      GyroActivation.values,
      gyro.activation,
      globalGyro.activation,
      overridden: _ownGyro && gyro.activation != globalGyro.activation,
      label: (a) => gameConfigGyroActivationLabel(strings, a),
      disabledReason: gyro.mode == GyroMode.native
          ? _nativeGyro
          : gyroCapabilities.supportsActivation
          ? null
          : 'Not available: gyro always on in this mode',
    ),
    GameConfigGyroSensitivityItem() => _row(
      _withCurrent(GyroConfig.sensitivityChoices, gyro.sensitivityPercent),
      gyro.sensitivityPercent,
      globalGyro.sensitivityPercent,
      overridden:
          _ownGyro && gyro.sensitivityPercent != globalGyro.sensitivityPercent,
      label: (percent) => '$percent %',
      disabledReason: gyro.mode == GyroMode.native
          ? _nativeGyro
          : gyro.mode == GyroMode.asMouse ||
                gyroCapabilities.supportsStickSensitivity
          ? null
          : 'Not available with this controller driver',
    ),
    GameConfigGyroInvertYItem() => _row(
      const [false, true],
      gyro.invertY,
      globalGyro.invertY,
      overridden: _ownGyro && gyro.invertY != globalGyro.invertY,
      label: (on) => strings.switchState(on: on),
      disabledReason: gyro.mode == GyroMode.native
          ? _nativeGyro
          : gyroCapabilities.supportsInvertY
          ? null
          : 'Not available with this controller driver',
    ),
    GameConfigPaddleItem(:final paddle) => _paddle(paddle),
    GameConfigOverrideItem(:final entry) => GameConfigRow(
      text: entry.valueText,
      globalText: entry.globalText,
      overridden: true,
    ),
    GameConfigResetAllItem() => GameConfigRow(
      disabledReason: hasOverrides
          ? null
          : strings.text('Follows the global profile'),
    ),
  };

  /// The game reads the sensor itself: nothing here reaches it.
  static const _nativeGyro = 'Set in the game in native mode';

  bool get _ownGyro => !isGlobal && ownController.gyro != null;

  bool get hasOverrides {
    final own = ownPerf;
    return own != null && (!own.isEmpty || own.enhancements.isNotEmpty) ||
        !isGlobal && !ownController.isEmpty;
  }

  GameConfigRow _row<T>(
    List<T> choices,
    T value,
    T global, {
    required bool overridden,
    required String Function(T value) label,
    String Function(T value)? globalLabel,
    String? disabledReason,
  }) => GameConfigRow(
    value: value,
    choices: choices,
    labels: [for (final choice in choices) label(choice)],
    text: label(value),
    globalText: (globalLabel ?? label)(global),
    overridden: overridden,
    disabledReason: disabledReason == null
        ? null
        : strings.text(disabledReason),
  );

  static List<int> _withCurrent(List<int> choices, int current) =>
      choices.contains(current) ? choices : ([...choices, current]..sort());

  GameConfigRow _perf(PerfField field) {
    final saved = effectivePerf.valueOf(field);
    final shown = saved ?? _machineValue(field);
    final choices = perfFieldChoices(
      field,
      machine: machine,
      isGlobal: isGlobal,
      current: shown,
      currentSplWatts: effectivePerf.tdpWatts ?? machine.quick.tdp?.current,
      currentSpptWatts: effectivePerf.tdpSpptWatts,
      currentGpuMaxMhz: effectivePerf.gpuClockMhz,
      currentTdpWatts: effectivePerf.tdpWatts,
    );
    String text(Object? value) => switch ((field, value, machine.screen)) {
      (PerfField.renderScalePercent, final int percent, final screen?) =>
        strings.pixelSize(renderSize(screen, percent)),
      _ => formatGameConfigField(field, value, strings),
    };
    return GameConfigRow(
      value: shown,
      choices: choices,
      labels: [for (final choice in choices) text(choice)],
      text: switch (field) {
        PerfField.tdpWatts => _tdpText(saved),
        PerfField.fpsLimit => [
          text(shown),
          // The rate the limit brings with it, when it draws more.
          if (costlyRefreshRate(
                effectivePerf.refreshRate,
                machine.display.screenRates,
              )
              case final hz? when shown != null)
            '$hz Hz',
        ].join(' · '),
        _ => text(shown),
      },
      globalText: text(perf.activeGlobal.valueOf(field)),
      overridden: ownPerf?.valueOf(field) != null,
      disabledReason: switch (field) {
        PerfField.cpuAffinityCores when game?.launchSpec.steamAppId != null =>
          strings.text('Not available for Steam games'),
        PerfField.renderScalePercent
            when game != null && game?.launchSpec.steamAppId == null =>
          strings.text('Only for Steam games'),
        _ => switch (machine.missingReason(field)) {
          final reason? => strings.text(reason),
          null => null,
        },
      },
    );
  }

  /// Nothing saved: what the machine does by itself, where that is known and
  /// not lowered while on the home.
  Object? _machineValue(PerfField field) => switch (field) {
    PerfField.cpuBoost => machine.quick.cpuBoost,
    PerfField.smtEnabled => machine.quick.smtEnabled,
    PerfField.allowTearing => machine.display.allowTearing,
    PerfField.tdpBoostCapped => false,
    PerfField.autoTdpEnabled => false,
    PerfField.autoTdpMinWatts => GamePerfProfile.defaultAutoTdpMinWatts,
    PerfField.scalingFilter => machine.display.scalingFilter,
    PerfField.scalingMode => machine.display.scalingMode,
    PerfField.sharpness => machine.display.sharpness,
    PerfField.vrs => machine.display.vrs,
    PerfField.renderScalePercent => 100,
    _ => null,
  };

  /// Outside the custom mode the power belongs to the mode in force: no figure
  /// is known for it.
  String _tdpText(Object? watts) {
    final mode = effectivePerf.performanceProfile;
    if (mode != null && mode != customProfile) {
      return strings.text('Set by the mode');
    }
    return formatGameConfigField(PerfField.tdpWatts, watts, strings);
  }

  GameConfigRow _gpuManual() {
    final global = perf.activeGlobal.gpuClockMhz;
    final reason =
        machine.missingReason(PerfField.gpuClockMhz) ??
        // No game can hand the clock back to the driver against the global
        // profile.
        (!isGlobal && global != null ? 'Fixed by the global profile' : null);
    return GameConfigRow(
      value: effectivePerf.gpuClockMhz != null,
      choices: const [false, true],
      globalText: global != null
          ? formatGameConfigField(PerfField.gpuClockMhz, global, strings)
          : strings.switchState(on: false),
      overridden:
          ownPerf?.gpuClockMhz != null || ownPerf?.gpuClockMinMhz != null,
      disabledReason: reason == null ? null : strings.text(reason),
    );
  }

  GameConfigRow _vramManual() {
    final global = perf.activeGlobal.vramLimitMb;
    final globalOn = global != null && global > 0;
    final effective = effectivePerf.vramLimitMb;
    return GameConfigRow(
      value: effective != null && effective > 0,
      choices: const [false, true],
      globalText: globalOn
          ? formatGameConfigField(PerfField.vramLimitMb, global, strings)
          : strings.switchState(on: false),
      overridden: ownPerf?.vramLimitMb != null,
    );
  }

  GameConfigRow _option(EnhancementOption option) {
    final values = enhancements;
    final id = values[option];
    String text(String id) => formatGameConfigOption(option, id, strings);
    final gap = option.isMissing(missing)
        ? missing[option.key]
        : missing[enhancementOf(option).id];
    final String? reason;
    if (gap != null) {
      reason = gap.label;
    } else if (obstacles[option.key] case final obstacle?) {
      reason = obstacle;
    } else if (!values.applies(option)) {
      reason = option.needs == makoLoad
          ? 'Turn MAKO on first'
          : 'Depends on an option that is off';
    } else {
      reason = null;
    }
    return GameConfigRow(
      value: id,
      choices: [for (final choice in option.choices) choice.id],
      labels: [for (final choice in option.choices) text(choice.id)],
      text: text(id),
      globalText: text(
        EnhancementValues(perf.activeGlobal.enhancements)[option],
      ),
      overridden: ownPerf?.enhancements.containsKey(option.key) ?? false,
      disabledReason: reason == null ? null : strings.text(reason),
      pinnable: isGlobal && gap == null,
      pinned: pins.contains(option.key),
    );
  }

  GameConfigRow _paddle(String paddle) {
    final global = controllers.global.paddleMappings[paddle];
    final own = isGlobal ? null : ownController.paddleMappings[paddle];
    final value = own ?? global;
    final choices = <String?>[
      // A game cannot empty a paddle the global profile maps.
      if (isGlobal || global == null) null,
      ...ControllerProfile.targetButtonChoices,
      if (value != null &&
          !ControllerProfile.targetButtonChoices.contains(value))
        value,
    ];
    return _row(
      choices,
      value,
      global,
      overridden: own != null,
      label: (button) => button ?? strings.text('None'),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GameConfigValues &&
          other.game == game &&
          other.perf == perf &&
          other.controllers == controllers &&
          other.globalTarget == globalTarget &&
          other.gyroCapabilities == gyroCapabilities &&
          mapEquals(other.missing, missing) &&
          mapEquals(other.obstacles, obstacles) &&
          other.machine == machine &&
          other.hdr == hdr &&
          listEquals(other.pins, pins) &&
          other.strings.language == strings.language;

  @override
  int get hashCode => Object.hash(
    game,
    perf,
    controllers,
    globalTarget,
    gyroCapabilities,
    Object.hashAllUnordered(
      missing.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
    Object.hashAllUnordered(
      obstacles.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
    machine,
    hdr,
    Object.hashAll(pins),
    strings.language,
  );
}
