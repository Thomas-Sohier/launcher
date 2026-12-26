// Unified GameConfigView matching the Bazzite UI handoff (screenshots 12–16).
//
// Supports both `embedded: true` (inside Settings › Perfs & profils jeux) and
// `embedded: false` (full-screen from Options / Guide en jeu).
//
// Backed by real Riverpod stores when mounted under a `ProviderScope`:
// - Performance, display & enhancement profiles -> `perfProfilesProvider`
//   (live apply via `perfProfileApplierProvider` & `enhancementSessionProvider`,
//   hardware ranges/defaults from `quickSettingsProvider` & `perfMenuProvider`).
// - Virtual gamepad target, gyro & R4 back-paddle -> `controllerProfilesProvider`
//   / `controllerProfileEditorProvider` / `globalTargetGamepadProvider`.
// - Graceful in-memory fallback when mounted without a `ProviderScope` (e.g.
//   isolated widget previews) or when platform ports are unsupported.
//
// Local-only fields (no system port / store field yet):
// - `hdr` (Gamescope HDR toggle)
// - `vibrance` (display color vibrance)
// - `stickDeadzone` (analog stick deadzone)

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_editor.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart'
    as mako_mod;
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart'
    as opti_mod;
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Tabs of [GameConfigView].
enum GameConfigTab { performance, graphics, controller, summary }

/// Scope key representing the global default profile.
const String kGlobalGameScopeId = '__global__';

/// Hardware paddle key exposed by InputPlumber for Legion Go right paddle R4.
const String _kRightPaddleKey = 'RightPaddle1';

/// Simple game entry passed to the scope selector bar.
@immutable
class GameConfigScopeEntry {
  const GameConfigScopeEntry({required this.id, required this.label});

  final String id;
  final String label;
}

/// UI-only fields that have no backing system port or persistent store yet.
@immutable
class _LocalOnlyValues {
  const _LocalOnlyValues({
    this.hdr = false,
    this.vibrance = 100,
    this.stickDeadzone = 8,
  });

  final bool hdr;
  final int vibrance;
  final int stickDeadzone;

  _LocalOnlyValues copyWith({bool? hdr, int? vibrance, int? stickDeadzone}) =>
      _LocalOnlyValues(
        hdr: hdr ?? this.hdr,
        vibrance: vibrance ?? this.vibrance,
        stickDeadzone: stickDeadzone ?? this.stickDeadzone,
      );
}

/// Snapshot of resolved global + current-scope values for one build pass.
@immutable
class _ResolvedView {
  const _ResolvedView({
    required this.isGlobal,
    required this.scopeId,
    required this.perfProfiles,
    required this.controllerProfiles,
    required this.globalTarget,
    required this.hardware,
    required this.perfMenu,
    required this.localGlobal,
    required this.localCurrent,
  });

  final bool isGlobal;
  final String scopeId;
  final PerfProfiles perfProfiles;
  final ControllerProfiles controllerProfiles;
  final GamepadTarget globalTarget;
  final QuickSettings hardware;
  final PerfMenuState perfMenu;
  final _LocalOnlyValues localGlobal;
  final _LocalOnlyValues localCurrent;

  GamePerfProfile get globalPerf => perfProfiles.activeGlobal;

  GamePerfProfile? get appPerf {
    if (isGlobal) return null;
    final profile = perfProfiles.apps[scopeId];
    return profile != null && profile.enabled ? profile : null;
  }

  GamePerfProfile get effectivePerf =>
      isGlobal ? globalPerf : perfProfiles.resolveConfigForGame(scopeId);

  EnhancementValues get globalEnh => EnhancementValues(globalPerf.enhancements);

  EnhancementValues get effectiveEnh =>
      isGlobal ? globalEnh : globalEnh.under(appPerf?.enhancements ?? const {});

  ControllerProfile get globalCtrl => controllerProfiles.global;

  ControllerProfile? get appCtrl =>
      isGlobal ? null : controllerProfiles.apps[scopeId];

  GamepadTarget get effectiveTarget =>
      isGlobal ? globalTarget : (appCtrl?.targetGamepad ?? globalTarget);

  GyroConfig get globalGyro => controllerProfiles.gyroFor(null);

  GyroConfig get effectiveGyro =>
      controllerProfiles.gyroFor(isGlobal ? null : scopeId);

  String? get globalPaddleR4 => globalCtrl.paddleMappings[_kRightPaddleKey];

  String? get effectivePaddleR4 => isGlobal
      ? globalPaddleR4
      : (appCtrl?.paddleMappings[_kRightPaddleKey] ?? globalPaddleR4);

  String get globalPowerMode => globalPerf.performanceProfile ?? 'balanced';

  String get effectivePowerMode =>
      effectivePerf.performanceProfile ?? 'balanced';

  int get tdpMin => hardware.tdp?.min ?? 5;

  int get tdpMax {
    final max = hardware.tdp?.max ?? 30;
    return max > tdpMin ? max : tdpMin + 1;
  }

  int _nominalTdpFor(GamePerfProfile profile) {
    final mode = profile.performanceProfile ?? 'balanced';
    if (profile.tdpWatts case final watts? when mode == customProfile) {
      return watts.clamp(tdpMin, tdpMax);
    }
    return switch (mode) {
      'low-power' => 8,
      'performance' => 25,
      'custom' => (hardware.tdp?.current ?? 15).clamp(tdpMin, tdpMax),
      _ => 15,
    }.clamp(tdpMin, tdpMax);
  }

  int get globalTdpWatts => _nominalTdpFor(globalPerf);

  int get effectiveTdpWatts => _nominalTdpFor(effectivePerf);

  int get globalFpsLimit =>
      globalPerf.fpsLimit ?? perfMenu.display.fpsLimit ?? 60;

  int get effectiveFpsLimit =>
      effectivePerf.fpsLimit ?? perfMenu.display.fpsLimit ?? 60;

  List<int> get refreshSteps {
    final rates = perfMenu.display.screenRates;
    if (rates.isEmpty) return const [60, 144];
    final sorted = [...rates]..sort();
    return sorted;
  }

  int _resolveRefresh(GamePerfProfile profile) {
    final stored = profile.refreshRate;
    if (stored != null) return stored;
    final live = perfMenu.display.refreshRate;
    if (live != null && live > 0) return live;
    final steps = refreshSteps;
    return steps.contains(60) ? 60 : steps.first;
  }

  int get globalRefreshHz => _resolveRefresh(globalPerf);

  int get effectiveRefreshHz => _resolveRefresh(effectivePerf);

  int get gpuClockMin => hardware.gpuClock?.min ?? 600;

  int get gpuClockMax {
    final max = hardware.gpuClock?.effectiveMax ?? 1600;
    return max > gpuClockMin ? max : gpuClockMin + 100;
  }

  bool get globalManualGpuClock => globalPerf.gpuClockMhz != null;

  bool get effectiveManualGpuClock => effectivePerf.gpuClockMhz != null;

  int get globalGpuClockMhz =>
      (globalPerf.gpuClockMhz ?? hardware.gpuClock?.current ?? 1200).clamp(
        gpuClockMin,
        gpuClockMax,
      );

  int get effectiveGpuClockMhz =>
      (effectivePerf.gpuClockMhz ?? hardware.gpuClock?.current ?? 1200).clamp(
        gpuClockMin,
        gpuClockMax,
      );

  bool get globalCpuBoost => globalPerf.cpuBoost ?? hardware.cpuBoost ?? true;

  bool get effectiveCpuBoost =>
      effectivePerf.cpuBoost ?? hardware.cpuBoost ?? true;

  bool get globalSmt => globalPerf.smtEnabled ?? hardware.smtEnabled ?? true;

  bool get effectiveSmt =>
      effectivePerf.smtEnabled ?? hardware.smtEnabled ?? true;

  bool get globalHalfRateShading =>
      (globalPerf.vrs ?? perfMenu.display.vrs) == VrsMode.x2;

  bool get effectiveHalfRateShading =>
      (effectivePerf.vrs ?? perfMenu.display.vrs) == VrsMode.x2;

  String get globalScalingMode => _scalingKey(globalPerf);

  String get effectiveScalingMode => _scalingKey(effectivePerf);

  int get globalFsrSharpness =>
      (globalPerf.sharpness ?? perfMenu.display.sharpness ?? 2).clamp(
        0,
        DisplayPerfPort.maxSharpness,
      );

  int get effectiveFsrSharpness =>
      (effectivePerf.sharpness ?? perfMenu.display.sharpness ?? 2).clamp(
        0,
        DisplayPerfPort.maxSharpness,
      );

  PerfOverlayLevel get globalStatsLevel =>
      globalPerf.perfOverlayLevel ?? perfMenu.overlay ?? PerfOverlayLevel.off;

  PerfOverlayLevel get effectiveStatsLevel =>
      effectivePerf.perfOverlayLevel ??
      perfMenu.overlay ??
      PerfOverlayLevel.off;

  String get globalOptiScalerUpscaler => globalEnh[opti_mod.optiscalerUpscaler];

  String get effectiveOptiScalerUpscaler =>
      effectiveEnh[opti_mod.optiscalerUpscaler];

  String get globalOptiScalerRatio => globalEnh[opti_mod.optiscalerQuality];

  String get effectiveOptiScalerRatio =>
      effectiveEnh[opti_mod.optiscalerQuality];

  bool get globalMakoEnabled =>
      globalEnh.isOn(mako_mod.makoLoad) &&
      globalEnh[mako_mod.makoOutput] != 'off';

  bool get effectiveMakoEnabled =>
      effectiveEnh.isOn(mako_mod.makoLoad) &&
      effectiveEnh[mako_mod.makoOutput] != 'off';

  String get globalMakoMultiplier =>
      globalMakoEnabled ? globalEnh[mako_mod.makoOutput] : 'off';

  String get effectiveMakoMultiplier =>
      effectiveMakoEnabled ? effectiveEnh[mako_mod.makoOutput] : 'off';

  static String _scalingKey(GamePerfProfile profile) {
    if (profile.scalingMode == ScalingMode.integer) return 'integer';
    return switch (profile.scalingFilter) {
      ScalingFilter.fsr => 'fsr',
      ScalingFilter.nearest || ScalingFilter.pixel => 'sharp',
      _ => 'linear',
    };
  }
}

@immutable
class _DiffEntry {
  const _DiffEntry({
    required this.label,
    required this.globalValue,
    required this.overrideValue,
    required this.onReset,
  });

  final String label;
  final String globalValue;
  final String overrideValue;
  final VoidCallback onReset;
}

@immutable
class _FocusEntry {
  const _FocusEntry({this.onActivate, this.onStep});

  final VoidCallback? onActivate;
  final ValueChanged<int>? onStep;
}

/// Unified Global & Per-game performance, graphics and controller profile view.
class GameConfigView extends StatefulWidget {
  const GameConfigView({
    super.key,
    this.embedded = true,
    this.initialScopeId = kGlobalGameScopeId,
    this.initialTab = GameConfigTab.performance,
    this.games = const [
      GameConfigScopeEntry(id: 'moonlight', label: 'Moonlight'),
      GameConfigScopeEntry(id: 'balatro', label: 'Balatro'),
      GameConfigScopeEntry(id: 'retroarch', label: 'RetroArch'),
    ],
    this.onBack,
    this.onOpenFullscreen,
    this.onScopeChanged,
    this.onTabChanged,
    this.onHelp,
    this.onToggleQuickPin,
  });

  final bool embedded;
  final String initialScopeId;
  final GameConfigTab initialTab;
  final List<GameConfigScopeEntry> games;
  final VoidCallback? onBack;
  final ValueChanged<String>? onOpenFullscreen;
  final ValueChanged<String>? onScopeChanged;
  final ValueChanged<GameConfigTab>? onTabChanged;

  /// Optional callback invoked when the user asks for help (`+` button/key).
  final VoidCallback? onHelp;

  /// Optional callback invoked when the user toggles quick-menu pinning (`Y`).
  final VoidCallback? onToggleQuickPin;

  @override
  State<GameConfigView> createState() => _GameConfigViewState();
}

class _GameConfigViewState extends State<GameConfigView> {
  static const _fpsSteps = [0, 30, 40, 45, 60, 90, 120, 144];
  static const _paddleSteps = <String?>[
    null,
    'A',
    'B',
    'X',
    'Y',
    'L3',
    'R3',
    'LB',
    'RB',
  ];

  static const _powerModes = [
    'low-power',
    'balanced',
    'performance',
    customProfile,
  ];
  static const _optiUpscalers = ['auto', 'fsr31', 'xess', 'dlss'];
  static const _optiRatios = ['auto', '1.3', '1.5', '1.7', '2.0'];
  static const _makoMultipliers = ['off', 'x2', 'x3', 'x4'];
  static const _scalingModes = ['linear', 'sharp', 'integer', 'fsr'];
  static const _gamepadTargets = [GamepadTarget.xb360, GamepadTarget.ds5];
  static const _gyroModes = [
    GyroMode.off,
    GyroMode.native,
    GyroMode.asMouse,
    GyroMode.asRightStick,
  ];
  static const _gyroActivations = [
    GyroActivation.holdL2,
    GyroActivation.holdPaddle,
    GyroActivation.always,
  ];

  final FocusNode _focusNode = FocusNode(debugLabel: 'GameConfigView');
  final Map<int, GlobalKey> _itemKeys = {};

  late String _scopeId = widget.initialScopeId;
  late GameConfigTab _tab = widget.initialTab;
  int _focusedIndex = 0;
  late int _scopeFocusIndex = _indexForScope(_scopeId);

  // Fallback stores used only when rendered outside any `ProviderScope`.
  PerfProfiles _fallbackPerf = PerfProfiles.empty;
  ControllerProfiles _fallbackController = ControllerProfiles.empty;

  // Local-only state for options without a system port yet (HDR, vibrance,
  // stick deadzone).
  _LocalOnlyValues _localGlobal = const _LocalOnlyValues();
  final Map<String, _LocalOnlyValues> _localPerGame = {};

  bool _hardwareLoaded = false;

  List<String> get _scopeIds => [
    kGlobalGameScopeId,
    for (final game in widget.games) game.id,
  ];

  int _indexForScope(String id) {
    final idx = _scopeIds.indexOf(id);
    return idx < 0 ? 0 : idx;
  }

  @override
  void didUpdateWidget(covariant GameConfigView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialScopeId != oldWidget.initialScopeId) {
      _scopeId = widget.initialScopeId;
      _scopeFocusIndex = _indexForScope(_scopeId);
    }
    if (widget.initialTab != oldWidget.initialTab) {
      _tab = widget.initialTab;
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  bool get _isGlobal => _scopeId == kGlobalGameScopeId;

  String _scopeLabel(AppStrings strings) {
    if (_isGlobal) return strings.text('Global');
    return widget.games.where((g) => g.id == _scopeId).firstOrNull?.label ??
        _scopeId;
  }

  static bool _hasProviderScope(BuildContext context) =>
      context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() !=
      null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_hardwareLoaded && _hasProviderScope(context)) {
      _hardwareLoaded = true;
      final container = ProviderScope.containerOf(context, listen: false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (container.read(quickSettingsProvider) ==
            QuickSettings.unavailable) {
          unawaited(container.read(quickSettingsProvider.notifier).load());
        }
      });
    }
  }

  _ResolvedView _resolveView(WidgetRef? ref) {
    final perfProfiles = ref == null
        ? _fallbackPerf
        : (ref.watch(perfProfilesProvider).value ?? PerfProfiles.empty);
    final controllerProfiles = ref == null
        ? _fallbackController
        : ref.watch(controllerProfilesProvider);
    final globalTarget = ref == null
        ? (_fallbackController.global.targetGamepad ?? GamepadTarget.xb360)
        : ref.watch(globalTargetGamepadProvider);
    final hardware = ref == null
        ? QuickSettings.unavailable
        : ref.watch(quickSettingsProvider);
    final perfMenu = ref == null
        ? PerfMenuState.unavailable
        : ref.watch(perfMenuProvider);
    final localCurrent = _isGlobal
        ? _localGlobal
        : (_localPerGame[_scopeId] ?? _localGlobal);

    return _ResolvedView(
      isGlobal: _isGlobal,
      scopeId: _scopeId,
      perfProfiles: perfProfiles,
      controllerProfiles: controllerProfiles,
      globalTarget: globalTarget,
      hardware: hardware,
      perfMenu: perfMenu,
      localGlobal: _localGlobal,
      localCurrent: localCurrent,
    );
  }

  void _updateLocal(_LocalOnlyValues Function(_LocalOnlyValues v) change) {
    setState(() {
      if (_isGlobal) {
        _localGlobal = change(_localGlobal);
      } else {
        final base = _localPerGame[_scopeId] ?? _localGlobal;
        _localPerGame[_scopeId] = change(base);
      }
    });
  }

  void _setPerfFields(WidgetRef? ref, List<(PerfField, Object?)> updates) {
    if (updates.isEmpty) return;
    if (ref == null) {
      setState(() {
        var next = _fallbackPerf;
        for (final (field, value) in updates) {
          if (_isGlobal) {
            next = next.withGlobalField(field, value);
          } else if (value == null) {
            next = next.withoutGameField(_scopeId, field);
          } else {
            next = next.withGameField(_scopeId, field, value);
          }
        }
        _fallbackPerf = next;
      });
      return;
    }
    final scopeId = _scopeId;
    final isGlobal = _isGlobal;
    final notifier = ref.read(perfProfilesProvider.notifier);
    final applier = ref.read(perfProfileApplierProvider);
    unawaited(() async {
      final appliedFields = <PerfField>{};
      for (final (field, value) in updates) {
        appliedFields.add(field);
        if (isGlobal) {
          await notifier.setGlobalField(field, value);
        } else if (value == null) {
          await notifier.clearGameField(scopeId, field);
        } else {
          await notifier.setGameField(scopeId, field, value);
        }
      }
      if (isGlobal) {
        if (applier.appliedId == null) {
          for (final (field, value) in updates) {
            await applier.applyHomeField(field, value);
          }
        }
      } else if (applier.appliedId == scopeId) {
        await applier.reapply(
          scopeId,
          fields: appliedFields,
          manualOverride: true,
        );
      }
    }());
  }

  void _clearGamePerfFields(WidgetRef? ref, List<PerfField> fields) {
    if (_isGlobal || fields.isEmpty) return;
    if (ref == null) {
      setState(() {
        var next = _fallbackPerf;
        for (final field in fields) {
          next = next.withoutGameField(_scopeId, field);
        }
        _fallbackPerf = next;
      });
      return;
    }
    final scopeId = _scopeId;
    final notifier = ref.read(perfProfilesProvider.notifier);
    final applier = ref.read(perfProfileApplierProvider);
    unawaited(() async {
      for (final field in fields) {
        await notifier.clearGameField(scopeId, field);
      }
      if (applier.appliedId == scopeId) {
        await applier.reapply(scopeId, fields: fields.toSet());
      }
    }());
  }

  void _setEnhancements(
    WidgetRef? ref,
    List<(EnhancementOption, String)> updates,
  ) {
    if (updates.isEmpty) return;
    if (ref == null) {
      setState(() {
        var next = _fallbackPerf;
        for (final (option, value) in updates) {
          next = _isGlobal
              ? next.withGlobalEnhancement(option.key, value)
              : next.withGameEnhancement(_scopeId, option.key, value);
        }
        _fallbackPerf = next;
      });
      return;
    }
    final scopeId = _scopeId;
    final isGlobal = _isGlobal;
    final notifier = ref.read(perfProfilesProvider.notifier);
    final session = ref.read(enhancementSessionProvider);
    unawaited(() async {
      var shouldRefresh = false;
      for (final (option, value) in updates) {
        if (isGlobal) {
          await notifier.setGlobalEnhancement(option.key, value);
        } else {
          await notifier.setGameEnhancement(scopeId, option.key, value);
        }
        if (option.live ||
            (!isGlobal && session.isLoaded(enhancementOf(option), scopeId))) {
          shouldRefresh = true;
        }
      }
      if (shouldRefresh) {
        try {
          await session.refresh();
        } on EnhancementException catch (e) {
          Log.perf.warning('enhancement refresh failed', e);
        }
      }
    }());
  }

  void _clearGameEnhancements(WidgetRef? ref, List<EnhancementOption> options) {
    if (_isGlobal || options.isEmpty) return;
    if (ref == null) {
      setState(() {
        var next = _fallbackPerf;
        for (final option in options) {
          next = next.withoutGameEnhancement(_scopeId, option.key);
        }
        _fallbackPerf = next;
      });
      return;
    }
    final scopeId = _scopeId;
    final notifier = ref.read(perfProfilesProvider.notifier);
    final session = ref.read(enhancementSessionProvider);
    unawaited(() async {
      var shouldRefresh = false;
      for (final option in options) {
        await notifier.clearGameEnhancement(scopeId, option.key);
        if (option.live || session.isLoaded(enhancementOf(option), scopeId)) {
          shouldRefresh = true;
        }
      }
      if (shouldRefresh) {
        try {
          await session.refresh();
        } on EnhancementException catch (e) {
          Log.perf.warning('enhancement refresh failed after reset', e);
        }
      }
    }());
  }

  void _setTargetGamepad(WidgetRef? ref, GamepadTarget? target) {
    if (ref == null) {
      setState(() {
        _fallbackController = _isGlobal
            ? _fallbackController.withGlobal(
                _fallbackController.global.withTarget(target),
              )
            : _fallbackController.withApp(
                _scopeId,
                _fallbackController.forApp(_scopeId).withTarget(target),
              );
      });
      return;
    }
    final editor = ref.read(controllerProfileEditorProvider);
    unawaited(editor.setTarget(_isGlobal ? null : _scopeId, target));
  }

  void _setGyro(WidgetRef? ref, GyroConfig? config) {
    if (ref == null) {
      setState(() {
        _fallbackController = _isGlobal
            ? _fallbackController.withGlobal(
                _fallbackController.global.withGyro(config),
              )
            : _fallbackController.withApp(
                _scopeId,
                _fallbackController.forApp(_scopeId).withGyro(config),
              );
      });
      return;
    }
    final editor = ref.read(controllerProfileEditorProvider);
    unawaited(editor.setGyro(_isGlobal ? null : _scopeId, config));
  }

  void _resetGyroField(
    WidgetRef? ref,
    _ResolvedView view,
    GyroConfig Function(GyroConfig current, GyroConfig global) reset,
  ) {
    if (_isGlobal) return;
    final next = reset(view.effectiveGyro, view.globalGyro);
    _setGyro(ref, next == view.globalGyro ? null : next);
  }

  void _setPaddleR4(WidgetRef? ref, String? target) {
    if (ref == null) {
      setState(() {
        _fallbackController = _isGlobal
            ? _fallbackController.withGlobal(
                _fallbackController.global.withPaddle(_kRightPaddleKey, target),
              )
            : _fallbackController.withApp(
                _scopeId,
                _fallbackController
                    .forApp(_scopeId)
                    .withPaddle(_kRightPaddleKey, target),
              );
      });
      return;
    }
    final editor = ref.read(controllerProfileEditorProvider);
    unawaited(
      editor.setPaddle(_isGlobal ? null : _scopeId, _kRightPaddleKey, target),
    );
  }

  void _resetAllOverrides(WidgetRef? ref) {
    if (_isGlobal) return;
    final scopeId = _scopeId;
    setState(() {
      _localPerGame.remove(scopeId);
      if (ref == null) {
        _fallbackPerf = _fallbackPerf.withoutApp(scopeId);
        _fallbackController = _fallbackController.withoutApp(scopeId);
      }
    });
    if (ref == null) return;
    final perfNotifier = ref.read(perfProfilesProvider.notifier);
    final ctrlNotifier = ref.read(controllerProfilesProvider.notifier);
    final applier = ref.read(perfProfileApplierProvider);
    final ctrlEditor = ref.read(controllerProfileEditorProvider);
    final session = ref.read(enhancementSessionProvider);
    unawaited(() async {
      await perfNotifier.resetApp(scopeId);
      await ctrlNotifier.resetApp(scopeId);
      if (applier.appliedId == scopeId) {
        await applier.reapply(scopeId);
      }
      await ctrlEditor.apply(scopeId);
      try {
        await session.refresh();
      } on EnhancementException catch (e) {
        Log.perf.warning('enhancement refresh failed after reset all', e);
      }
    }());
  }

  List<_DiffEntry> _computeDiffs(
    WidgetRef? ref,
    _ResolvedView view,
    AppStrings strings,
  ) {
    if (view.isGlobal) return const [];
    final diffs = <_DiffEntry>[];

    void add(
      String label,
      String globalValue,
      String overrideValue,
      VoidCallback onReset, {
      required bool changed,
    }) {
      if (!changed) return;
      diffs.add(
        _DiffEntry(
          label: label,
          globalValue: globalValue,
          overrideValue: overrideValue,
          onReset: onReset,
        ),
      );
    }

    final onLabel = strings.isFrench ? 'Activé' : 'On';
    final offLabel = strings.isFrench ? 'Désactivé' : 'Off';

    final appPerf = view.appPerf;
    add(
      strings.text('Power mode'),
      _powerModeLabel(view.globalPowerMode, strings),
      _powerModeLabel(view.effectivePowerMode, strings),
      () => _clearGamePerfFields(ref, const [PerfField.performanceProfile]),
      changed:
          appPerf?.performanceProfile != null &&
          view.effectivePowerMode != view.globalPowerMode,
    );
    add(
      strings.text('Power (TDP)'),
      '${view.globalTdpWatts} W',
      '${view.effectiveTdpWatts} W',
      () => _clearGamePerfFields(ref, const [PerfField.tdpWatts]),
      changed:
          appPerf?.tdpWatts != null &&
          view.effectiveTdpWatts != view.globalTdpWatts,
    );
    add(
      strings.text('FPS limit'),
      _fpsLabel(view.globalFpsLimit, strings),
      _fpsLabel(view.effectiveFpsLimit, strings),
      () => _clearGamePerfFields(ref, const [PerfField.fpsLimit]),
      changed:
          appPerf?.fpsLimit != null &&
          view.effectiveFpsLimit != view.globalFpsLimit,
    );
    add(
      strings.text('Screen refresh rate'),
      _refreshLabel(view.globalRefreshHz, strings),
      _refreshLabel(view.effectiveRefreshHz, strings),
      () => _clearGamePerfFields(ref, const [PerfField.refreshRate]),
      changed:
          appPerf?.refreshRate != null &&
          view.effectiveRefreshHz != view.globalRefreshHz,
    );
    add(
      strings.text('Manual GPU clock'),
      view.globalManualGpuClock ? '${view.globalGpuClockMhz} MHz' : 'Auto',
      view.effectiveManualGpuClock
          ? '${view.effectiveGpuClockMhz} MHz'
          : 'Auto',
      () => _clearGamePerfFields(ref, const [PerfField.gpuClockMhz]),
      changed:
          appPerf?.gpuClockMhz != null &&
          (view.effectiveManualGpuClock != view.globalManualGpuClock ||
              view.effectiveGpuClockMhz != view.globalGpuClockMhz),
    );
    add(
      strings.text('CPU Boost'),
      view.globalCpuBoost ? onLabel : offLabel,
      view.effectiveCpuBoost ? onLabel : offLabel,
      () => _clearGamePerfFields(ref, const [PerfField.cpuBoost]),
      changed:
          appPerf?.cpuBoost != null &&
          view.effectiveCpuBoost != view.globalCpuBoost,
    );
    add(
      strings.text('SMT (logical threads)'),
      view.globalSmt ? onLabel : offLabel,
      view.effectiveSmt ? onLabel : offLabel,
      () => _clearGamePerfFields(ref, const [PerfField.smtEnabled]),
      changed:
          appPerf?.smtEnabled != null && view.effectiveSmt != view.globalSmt,
    );
    add(
      'Half-Rate Shading',
      view.globalHalfRateShading ? onLabel : offLabel,
      view.effectiveHalfRateShading ? onLabel : offLabel,
      () => _clearGamePerfFields(ref, const [PerfField.vrs]),
      changed:
          appPerf?.vrs != null &&
          view.effectiveHalfRateShading != view.globalHalfRateShading,
    );
    add(
      strings.text('Image filter'),
      _scalingLabel(view.globalScalingMode, strings),
      _scalingLabel(view.effectiveScalingMode, strings),
      () => _clearGamePerfFields(ref, const [
        PerfField.scalingFilter,
        PerfField.scalingMode,
      ]),
      changed:
          (appPerf?.scalingFilter != null || appPerf?.scalingMode != null) &&
          view.effectiveScalingMode != view.globalScalingMode,
    );
    add(
      strings.text('FSR sharpness'),
      '${view.globalFsrSharpness}',
      '${view.effectiveFsrSharpness}',
      () => _clearGamePerfFields(ref, const [PerfField.sharpness]),
      changed:
          appPerf?.sharpness != null &&
          view.effectiveFsrSharpness != view.globalFsrSharpness,
    );
    add(
      strings.text('Stats (MangoHud)'),
      _statsLabel(view.globalStatsLevel, strings),
      _statsLabel(view.effectiveStatsLevel, strings),
      () => _clearGamePerfFields(ref, const [PerfField.perfOverlayLevel]),
      changed:
          appPerf?.perfOverlayLevel != null &&
          view.effectiveStatsLevel != view.globalStatsLevel,
    );
    add(
      'HDR',
      view.localGlobal.hdr ? onLabel : offLabel,
      view.localCurrent.hdr ? onLabel : offLabel,
      () => _updateLocal((b) => b.copyWith(hdr: view.localGlobal.hdr)),
      changed: view.localCurrent.hdr != view.localGlobal.hdr,
    );
    add(
      strings.text('Colour vibrance'),
      '${view.localGlobal.vibrance} %',
      '${view.localCurrent.vibrance} %',
      () =>
          _updateLocal((b) => b.copyWith(vibrance: view.localGlobal.vibrance)),
      changed: view.localCurrent.vibrance != view.localGlobal.vibrance,
    );
    add(
      'OptiScaler',
      '${_optiUpscalerLabel(view.globalOptiScalerUpscaler)} · '
          '${_optiRatioLabel(view.globalOptiScalerRatio, strings)}',
      '${_optiUpscalerLabel(view.effectiveOptiScalerUpscaler)} · '
          '${_optiRatioLabel(view.effectiveOptiScalerRatio, strings)}',
      () => _clearGameEnhancements(ref, const [
        opti_mod.optiscalerUpscaler,
        opti_mod.optiscalerQuality,
      ]),
      changed:
          view.effectiveOptiScalerUpscaler != view.globalOptiScalerUpscaler ||
          view.effectiveOptiScalerRatio != view.globalOptiScalerRatio,
    );
    add(
      'MAKO',
      view.globalMakoEnabled
          ? _makoOutputLabel(view.globalMakoMultiplier, strings)
          : 'Off',
      view.effectiveMakoEnabled
          ? _makoOutputLabel(view.effectiveMakoMultiplier, strings)
          : 'Off',
      () => _clearGameEnhancements(ref, const [
        mako_mod.makoLoad,
        mako_mod.makoOutput,
      ]),
      changed:
          view.effectiveMakoEnabled != view.globalMakoEnabled ||
          (view.effectiveMakoEnabled &&
              view.effectiveMakoMultiplier != view.globalMakoMultiplier),
    );
    add(
      strings.text('Virtual controller'),
      _gamepadLabel(view.globalTarget),
      _gamepadLabel(view.effectiveTarget),
      () => _setTargetGamepad(ref, null),
      changed:
          view.appCtrl?.targetGamepad != null &&
          view.effectiveTarget != view.globalTarget,
    );
    add(
      strings.text('Gyro mode'),
      _gyroModeLabel(view.globalGyro.mode, strings),
      _gyroModeLabel(view.effectiveGyro.mode, strings),
      () => _resetGyroField(ref, view, (c, g) => c.copyWith(mode: g.mode)),
      changed:
          view.appCtrl?.gyro != null &&
          view.effectiveGyro.mode != view.globalGyro.mode,
    );
    add(
      strings.text('Gyro activation'),
      _gyroActivationLabel(view.globalGyro.activation, strings),
      _gyroActivationLabel(view.effectiveGyro.activation, strings),
      () => _resetGyroField(
        ref,
        view,
        (c, g) => c.copyWith(activation: g.activation),
      ),
      changed:
          view.appCtrl?.gyro != null &&
          view.effectiveGyro.activation != view.globalGyro.activation,
    );
    add(
      strings.text('Gyro sensitivity'),
      '${view.globalGyro.sensitivityPercent} %',
      '${view.effectiveGyro.sensitivityPercent} %',
      () => _resetGyroField(
        ref,
        view,
        (c, g) => c.copyWith(sensitivityPercent: g.sensitivityPercent),
      ),
      changed:
          view.appCtrl?.gyro != null &&
          view.effectiveGyro.sensitivityPercent !=
              view.globalGyro.sensitivityPercent,
    );
    add(
      strings.text('Stick deadzone'),
      '${view.localGlobal.stickDeadzone} %',
      '${view.localCurrent.stickDeadzone} %',
      () => _updateLocal(
        (b) => b.copyWith(stickDeadzone: view.localGlobal.stickDeadzone),
      ),
      changed:
          view.localCurrent.stickDeadzone != view.localGlobal.stickDeadzone,
    );
    add(
      strings.text('Right paddle R4'),
      _paddleLabel(view.globalPaddleR4, strings),
      _paddleLabel(view.effectivePaddleR4, strings),
      () => _setPaddleR4(ref, null),
      changed:
          (view.appCtrl?.paddleMappings.containsKey(_kRightPaddleKey) ??
              false) &&
          view.effectivePaddleR4 != view.globalPaddleR4,
    );
    return diffs;
  }

  String _powerModeLabel(String mode, AppStrings strings) => switch (mode) {
    'low-power' => strings.text('Eco'),
    'balanced' => strings.text('Balanced'),
    'performance' => strings.text('Perf'),
    _ => strings.customModeShort,
  };

  String _fpsLabel(int fps, AppStrings strings) => fps == 0
      ? strings.text('Unlimited')
      : (strings.isFrench ? '$fps IPS' : '$fps FPS');

  String _refreshLabel(int hz, AppStrings strings) =>
      hz == 0 ? strings.text('Dynamic') : '$hz Hz';

  String _scalingLabel(String mode, AppStrings strings) => switch (mode) {
    'linear' => strings.text('Linear'),
    'sharp' => strings.text('Sharp'),
    'integer' => strings.text('Integer'),
    _ => 'FSR',
  };

  String _statsLabel(PerfOverlayLevel level, AppStrings strings) =>
      switch (level) {
        PerfOverlayLevel.off => 'Off',
        PerfOverlayLevel.fps => strings.isFrench ? 'IPS' : 'FPS',
        PerfOverlayLevel.compact => strings.isFrench ? 'Moyen' : 'Medium',
        PerfOverlayLevel.detail => strings.isFrench ? 'Complet' : 'Detailed',
      };

  String _optiUpscalerLabel(String id) => switch (id) {
    'auto' => 'Auto',
    'fsr31' => 'FSR 3.1',
    'fsr31_12' => 'FSR 3.1 (DX12)',
    'fsr22' => 'FSR 2.2',
    'xess' => 'XeSS',
    'dlss' => 'DLSS',
    _ => id.toUpperCase(),
  };

  String _optiRatioLabel(String id, AppStrings strings) => switch (id) {
    'auto' => 'Auto',
    '1.0' => strings.isFrench ? '1,0×' : '1.0×',
    '1.3' => strings.isFrench ? '1,3×' : '1.3×',
    '1.5' => strings.isFrench ? '1,5×' : '1.5×',
    '1.7' => strings.isFrench ? '1,7×' : '1.7×',
    '2.0' => strings.isFrench ? '2,0×' : '2.0×',
    '3.0' => strings.isFrench ? '3,0×' : '3.0×',
    _ => id,
  };

  String _makoOutputLabel(String id, AppStrings strings) => switch (id) {
    'off' => 'Off',
    'screen' => strings.text('Screen'),
    '60' => strings.isFrench ? '60 IPS' : '60 FPS',
    '90' => strings.isFrench ? '90 IPS' : '90 FPS',
    '120' => strings.isFrench ? '120 IPS' : '120 FPS',
    '144' => strings.isFrench ? '144 IPS' : '144 FPS',
    'x2' => '×2',
    'x3' => '×3',
    'x4' => '×4',
    _ => id,
  };

  String _gamepadLabel(GamepadTarget pad) => switch (pad) {
    GamepadTarget.ds5 => 'DualSense (Gyro)',
    GamepadTarget.xb360 => 'Xbox 360',
  };

  String _gyroModeLabel(GyroMode mode, AppStrings strings) => switch (mode) {
    GyroMode.native => strings.text('Native'),
    GyroMode.asMouse => strings.text('Mouse'),
    GyroMode.asRightStick => strings.isFrench ? 'Stick D' : 'R Stick',
    GyroMode.off => 'Off',
  };

  String _gyroActivationLabel(GyroActivation activation, AppStrings strings) =>
      switch (activation) {
        GyroActivation.holdL2 => strings.isFrench ? 'Visée L2' : 'Aim L2',
        GyroActivation.holdL1 => strings.isFrench ? 'Visée L1' : 'Aim L1',
        GyroActivation.holdPaddle => strings.text('Paddle'),
        GyroActivation.always => strings.text('Always'),
        GyroActivation.toggle => strings.text('Toggle'),
      };

  String _paddleLabel(String? target, AppStrings strings) =>
      target == null || target.isEmpty
      ? strings.text('Default')
      : target.toUpperCase();

  @override
  Widget build(BuildContext context) {
    if (_hasProviderScope(context)) {
      return Consumer(
        builder: (context, ref, _) => _buildWithRef(context, ref),
      );
    }
    return _buildWithRef(context, null);
  }

  void _selectScope(String id, {int? focusIndex}) {
    setState(() {
      _scopeId = id;
      _scopeFocusIndex = _indexForScope(id);
      if (focusIndex != null) _focusedIndex = focusIndex;
    });
    widget.onScopeChanged?.call(id);
  }

  void _selectTab(GameConfigTab tab, {int? focusIndex}) {
    setState(() {
      _tab = tab;
      if (focusIndex != null) _focusedIndex = focusIndex;
    });
    widget.onTabChanged?.call(tab);
  }

  void _stepTab(int delta) {
    const tabs = GameConfigTab.values;
    final next = tabs[(_tab.index + delta + tabs.length) % tabs.length];
    setState(() => _tab = next);
    widget.onTabChanged?.call(next);
  }

  void _moveFocus(int delta, int count) {
    if (count <= 0) return;
    final current = _focusedIndex.clamp(0, count - 1);
    final next = (current + delta + count) % count;
    setState(() => _focusedIndex = next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final itemContext = _itemKeys[next]?.currentContext;
      if (itemContext == null) return;
      unawaited(
        Scrollable.ensureVisible(
          itemContext,
          duration: context.motion.fast,
          curve: context.motion.standard,
          alignment: 0.25,
        ),
      );
    });
  }

  void _setFocus(int index) {
    if (_focusedIndex != index) {
      setState(() => _focusedIndex = index);
    }
    if (!_focusNode.hasFocus) _focusNode.requestFocus();
  }

  Widget _keyedItem(int index, Widget child) => KeyedSubtree(
    key: _itemKeys.putIfAbsent(index, GlobalKey.new),
    child: child,
  );

  void _applyPowerMode(WidgetRef? ref, _ResolvedView view, String mode) {
    if (mode == customProfile) {
      _setPerfFields(ref, [
        (PerfField.performanceProfile, customProfile),
        (PerfField.tdpWatts, view.effectiveTdpWatts),
      ]);
    } else {
      _setPerfFields(ref, [
        (PerfField.performanceProfile, mode),
        (PerfField.tdpWatts, null),
      ]);
    }
  }

  void _toggleManualGpuClock(WidgetRef? ref, _ResolvedView view) {
    if (view.effectiveManualGpuClock) {
      _setPerfFields(ref, const [(PerfField.gpuClockMhz, null)]);
    } else {
      _setPerfFields(ref, [(PerfField.gpuClockMhz, view.effectiveGpuClockMhz)]);
    }
  }

  void _toggleMako(WidgetRef? ref, _ResolvedView view) {
    if (view.effectiveMakoEnabled) {
      _setEnhancements(ref, const [(mako_mod.makoLoad, 'off')]);
    } else {
      final storedOutput = view.effectiveEnh[mako_mod.makoOutput];
      _setEnhancements(ref, [
        (mako_mod.makoLoad, 'on'),
        if (storedOutput == 'off') (mako_mod.makoOutput, 'x2'),
      ]);
    }
  }

  void _applyMakoMultiplier(WidgetRef? ref, String v) {
    if (v == 'off') {
      _setEnhancements(ref, const [
        (mako_mod.makoOutput, 'off'),
        (mako_mod.makoLoad, 'off'),
      ]);
    } else {
      _setEnhancements(ref, [
        (mako_mod.makoLoad, 'on'),
        (mako_mod.makoOutput, v),
      ]);
    }
  }

  void _applyScalingMode(WidgetRef? ref, String v) {
    final updates = switch (v) {
      'sharp' => const [
        (PerfField.scalingFilter, ScalingFilter.nearest),
        (PerfField.scalingMode, ScalingMode.auto),
      ],
      'integer' => const [
        (PerfField.scalingFilter, ScalingFilter.nearest),
        (PerfField.scalingMode, ScalingMode.integer),
      ],
      'fsr' => const [
        (PerfField.scalingFilter, ScalingFilter.fsr),
        (PerfField.scalingMode, ScalingMode.auto),
      ],
      _ => const [
        (PerfField.scalingFilter, ScalingFilter.linear),
        (PerfField.scalingMode, ScalingMode.auto),
      ],
    };
    _setPerfFields(ref, updates);
  }

  List<_FocusEntry> _buildFocusEntries(
    WidgetRef? ref,
    _ResolvedView view,
    List<_DiffEntry> diffs,
  ) {
    final scopeIds = _scopeIds;
    final entries = <_FocusEntry>[
      // 0: Scope bar pills
      _FocusEntry(
        onActivate: () {
          final safeScope = _scopeFocusIndex.clamp(0, scopeIds.length - 1);
          _selectScope(scopeIds[safeScope], focusIndex: 0);
        },
        onStep: (delta) {
          final safeScope = _scopeFocusIndex.clamp(0, scopeIds.length - 1);
          final next = (safeScope + delta).clamp(0, scopeIds.length - 1);
          _selectScope(scopeIds[next], focusIndex: 0);
        },
      ),
      // 1: Category tabs
      _FocusEntry(onActivate: () => _stepTab(1), onStep: _stepTab),
    ];

    switch (_tab) {
      case GameConfigTab.performance:
        final refreshSteps = view.refreshSteps;
        entries.addAll([
          _FocusEntry(
            onStep: (d) => _stepChoice(
              _powerModes,
              view.effectivePowerMode,
              d,
              (mode) => _applyPowerMode(ref, view, mode),
            ),
          ),
          _FocusEntry(
            onStep: (d) => _setPerfFields(ref, [
              (PerfField.performanceProfile, customProfile),
              (
                PerfField.tdpWatts,
                (view.effectiveTdpWatts + d).clamp(view.tdpMin, view.tdpMax),
              ),
            ]),
          ),
          _FocusEntry(
            onStep: (d) => _stepInt(
              _fpsSteps,
              view.effectiveFpsLimit,
              d,
              (v) => _setPerfFields(ref, [(PerfField.fpsLimit, v)]),
            ),
          ),
          _FocusEntry(
            onStep: (d) => _stepInt(
              refreshSteps,
              view.effectiveRefreshHz,
              d,
              (v) => _setPerfFields(ref, [(PerfField.refreshRate, v)]),
            ),
          ),
          _FocusEntry(
            onActivate: () => _toggleManualGpuClock(ref, view),
            onStep: (_) => _toggleManualGpuClock(ref, view),
          ),
          if (view.effectiveManualGpuClock)
            _FocusEntry(
              onStep: (d) => _setPerfFields(ref, [
                (
                  PerfField.gpuClockMhz,
                  (view.effectiveGpuClockMhz + d * 50).clamp(
                    view.gpuClockMin,
                    view.gpuClockMax,
                  ),
                ),
              ]),
            ),
          _FocusEntry(
            onActivate: () => _setPerfFields(ref, [
              (PerfField.cpuBoost, !view.effectiveCpuBoost),
            ]),
            onStep: (_) => _setPerfFields(ref, [
              (PerfField.cpuBoost, !view.effectiveCpuBoost),
            ]),
          ),
          _FocusEntry(
            onActivate: () => _setPerfFields(ref, [
              (PerfField.smtEnabled, !view.effectiveSmt),
            ]),
            onStep: (_) => _setPerfFields(ref, [
              (PerfField.smtEnabled, !view.effectiveSmt),
            ]),
          ),
          _FocusEntry(
            onActivate: () => _setPerfFields(ref, [
              (
                PerfField.vrs,
                view.effectiveHalfRateShading ? VrsMode.off : VrsMode.x2,
              ),
            ]),
            onStep: (_) => _setPerfFields(ref, [
              (
                PerfField.vrs,
                view.effectiveHalfRateShading ? VrsMode.off : VrsMode.x2,
              ),
            ]),
          ),
        ]);
      case GameConfigTab.graphics:
        entries.addAll([
          _FocusEntry(
            onStep: (d) => _stepChoice(
              _optiUpscalers,
              view.effectiveOptiScalerUpscaler,
              d,
              (v) => _setEnhancements(ref, [(opti_mod.optiscalerUpscaler, v)]),
            ),
          ),
          _FocusEntry(
            onStep: (d) => _stepChoice(
              _optiRatios,
              view.effectiveOptiScalerRatio,
              d,
              (v) => _setEnhancements(ref, [(opti_mod.optiscalerQuality, v)]),
            ),
          ),
          _FocusEntry(
            onActivate: () => _toggleMako(ref, view),
            onStep: (_) => _toggleMako(ref, view),
          ),
          _FocusEntry(
            onStep: (d) => _stepChoice(
              _makoMultipliers,
              view.effectiveMakoMultiplier,
              d,
              (v) => _applyMakoMultiplier(ref, v),
            ),
          ),
          _FocusEntry(
            onStep: (d) => _stepChoice(
              _scalingModes,
              view.effectiveScalingMode,
              d,
              (v) => _applyScalingMode(ref, v),
            ),
          ),
          if (view.effectiveScalingMode == 'fsr')
            _FocusEntry(
              onStep: (d) => _setPerfFields(ref, [
                (
                  PerfField.sharpness,
                  (view.effectiveFsrSharpness + d).clamp(
                    0,
                    DisplayPerfPort.maxSharpness,
                  ),
                ),
              ]),
            ),
          _FocusEntry(
            onStep: (d) => _stepChoice(
              PerfOverlayLevel.values,
              view.effectiveStatsLevel,
              d,
              (v) => _setPerfFields(ref, [(PerfField.perfOverlayLevel, v)]),
            ),
          ),
          _FocusEntry(
            onActivate: () => _updateLocal((b) => b.copyWith(hdr: !b.hdr)),
            onStep: (_) => _updateLocal((b) => b.copyWith(hdr: !b.hdr)),
          ),
          _FocusEntry(
            onStep: (d) => _updateLocal(
              (b) => b.copyWith(vibrance: (b.vibrance + d * 5).clamp(70, 140)),
            ),
          ),
        ]);
      case GameConfigTab.controller:
        final gyro = view.effectiveGyro;
        entries.addAll([
          _FocusEntry(
            onStep: (d) => _stepChoice(
              _gamepadTargets,
              view.effectiveTarget,
              d,
              (v) => _setTargetGamepad(ref, v),
            ),
          ),
          _FocusEntry(
            onStep: (d) => _stepChoice(
              _gyroModes,
              gyro.mode,
              d,
              (v) => _setGyro(ref, gyro.copyWith(mode: v)),
            ),
          ),
          _FocusEntry(
            onStep: (d) => _stepChoice(
              _gyroActivations,
              gyro.activation,
              d,
              (v) => _setGyro(ref, gyro.copyWith(activation: v)),
            ),
          ),
          _FocusEntry(
            onStep: (d) => _setGyro(
              ref,
              gyro.copyWith(
                sensitivityPercent: (gyro.sensitivityPercent + d * 5).clamp(
                  GyroConfig.minSensitivity,
                  GyroConfig.maxSensitivity,
                ),
              ),
            ),
          ),
          _FocusEntry(
            onStep: (d) => _updateLocal(
              (b) =>
                  b.copyWith(stickDeadzone: (b.stickDeadzone + d).clamp(0, 25)),
            ),
          ),
          _FocusEntry(
            onStep: (d) => _stepNullableString(
              _paddleSteps,
              view.effectivePaddleR4,
              d,
              (v) => _setPaddleR4(ref, v),
            ),
          ),
        ]);
      case GameConfigTab.summary:
        if (!_isGlobal && diffs.isNotEmpty) {
          for (final diff in diffs) {
            entries.add(_FocusEntry(onActivate: diff.onReset));
          }
          entries.add(_FocusEntry(onActivate: () => _resetAllOverrides(ref)));
        }
    }

    return entries;
  }

  KeyEventResult _handleKeyEvent(
    KeyEvent event,
    WidgetRef? ref,
    List<_FocusEntry> entries,
  ) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (entries.isEmpty) return KeyEventResult.ignored;
    final safeFocus = _focusedIndex.clamp(0, entries.length - 1);
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp) {
      _moveFocus(-1, entries.length);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _moveFocus(1, entries.length);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      entries[safeFocus].onStep?.call(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      entries[safeFocus].onStep?.call(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space) {
      entries[safeFocus].onActivate?.call();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      _stepTab(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      _stepTab(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyX && !_isGlobal) {
      _resetAllOverrides(ref);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyY && widget.onToggleQuickPin != null) {
      widget.onToggleQuickPin!();
      return KeyEventResult.handled;
    }
    if ((key == LogicalKeyboardKey.add ||
            key == LogicalKeyboardKey.numpadAdd ||
            key == LogicalKeyboardKey.equal ||
            event.character == '+') &&
        widget.onHelp != null) {
      widget.onHelp!();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.backspace) {
      final onBack = widget.onBack;
      if (onBack != null) {
        onBack();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    return KeyEventResult.ignored;
  }

  Widget _buildWithRef(BuildContext context, WidgetRef? ref) {
    final strings = context.launcher.strings;
    final view = _resolveView(ref);
    final diffs = _computeDiffs(ref, view, strings);
    final entries = _buildFocusEntries(ref, view, diffs);
    final focusedIndex = _focusedIndex.clamp(0, entries.length - 1);
    final content = _buildBody(context, ref, view, diffs, focusedIndex);
    if (widget.embedded) {
      return Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: (_, event) => _handleKeyEvent(event, ref, entries),
        child: content,
      );
    }

    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (_, event) => _handleKeyEvent(event, ref, entries),
      child: ColoredBox(
        color: colors.background,
        child: SafeArea(
          child: Column(
            children: [
              Container(
                height: style.settings.headerHeight * .56,
                padding: EdgeInsets.symmetric(
                  horizontal: style.settings.headerHorizontalPadding * .5,
                ),
                decoration: surfaces.headerBar,
                child: Row(
                  children: [
                    Icon(
                      Icons.tune_rounded,
                      size: surfaces.consoleIconSize,
                      color: colors.accent,
                    ),
                    SizedBox(width: surfaces.consoleInlineGap),
                    Expanded(
                      child: Text(
                        '${strings.text('Profile')} · ${_scopeLabel(strings)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.consoleTopBarTitle,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width:
                          SettingsStyle.sidebarWidthFor(
                            MediaQuery.sizeOf(context).width,
                          ) *
                          .72,
                      child: _buildSidebar(
                        context,
                        diffs.length,
                        tabsFocused: focusedIndex == 1,
                      ),
                    ),
                    Container(
                      width: style.settings.hairline,
                      color: colors.divider,
                    ),
                    Expanded(child: content),
                  ],
                ),
              ),
              _buildFooter(context, ref),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSidebar(
    BuildContext context,
    int diffCount, {
    required bool tabsFocused,
  }) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    return ColoredBox(
      color: colors.chrome,
      child: Padding(
        padding: style.settings.sidebarPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: style.settings.sidebarSectionPadding(first: true),
              child: ConsoleSectionLabel(strings.text('Game profile')),
            ),
            for (final tab in GameConfigTab.values)
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: surfaces.consoleInlineGap,
                  vertical: surfaces.consoleSmallGap * .5,
                ),
                child: ConsoleCard(
                  active: _tab == tab,
                  focused: tabsFocused && _tab == tab,
                  onTap: () => _selectTab(tab, focusIndex: 1),
                  child: Row(
                    children: [
                      Icon(
                        _tabIcon(tab),
                        size: surfaces.consoleIconSize,
                        color: _tab == tab ? colors.accent : colors.muted,
                      ),
                      SizedBox(width: surfaces.consoleInlineGap),
                      Expanded(
                        child: Text(
                          _tabTitle(tab, strings),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style.text.consoleRowLabel.copyWith(
                            color: _tab == tab
                                ? colors.onSurface
                                : colors.muted,
                          ),
                        ),
                      ),
                      if (tab == GameConfigTab.summary && diffCount > 0)
                        Text('$diffCount', style: style.text.consoleValue),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFooter(BuildContext context, WidgetRef? ref) {
    final style = context.style;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    return Container(
      height: style.settings.footerHeight * .56,
      padding: EdgeInsets.symmetric(
        horizontal: style.settings.footerHorizontalPadding * .5,
      ),
      decoration: surfaces.footerBar,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (widget.onHelp != null) ...[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onHelp,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const ConsoleGlyph(label: '+'),
                  SizedBox(width: surfaces.consoleSmallGap * 1.5),
                  Text(
                    strings.text('Help'),
                    style: style.text.consoleRowDescription,
                  ),
                ],
              ),
            ),
            SizedBox(width: surfaces.consoleSectionGap),
          ],
          if (widget.onToggleQuickPin != null) ...[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onToggleQuickPin,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const ConsoleGlyph(label: 'Y'),
                  SizedBox(width: surfaces.consoleSmallGap * 1.5),
                  Text(
                    strings.text('Quick menu'),
                    style: style.text.consoleRowDescription,
                  ),
                ],
              ),
            ),
            SizedBox(width: surfaces.consoleSectionGap),
          ],
          if (!_isGlobal) ...[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _resetAllOverrides(ref),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const ConsoleGlyph(label: 'X'),
                  SizedBox(width: surfaces.consoleSmallGap * 1.5),
                  Text(
                    strings.isFrench ? 'Tout rétablir' : 'Reset all',
                    style: style.text.consoleRowDescription,
                  ),
                ],
              ),
            ),
            SizedBox(width: surfaces.consoleSectionGap),
          ],
          const ConsoleGlyph(label: 'A'),
          SizedBox(width: surfaces.consoleSmallGap * 1.5),
          Text(strings.text('Adjust'), style: style.text.consoleRowDescription),
          SizedBox(width: surfaces.consoleSectionGap),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onBack,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ConsoleGlyph(label: 'B'),
                SizedBox(width: surfaces.consoleSmallGap * 1.5),
                Text(
                  strings.text('Back'),
                  style: style.text.consoleRowDescription,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  IconData _tabIcon(GameConfigTab tab) => switch (tab) {
    GameConfigTab.performance => Icons.speed_rounded,
    GameConfigTab.graphics => Icons.monitor_outlined,
    GameConfigTab.controller => Icons.sports_esports_outlined,
    GameConfigTab.summary => Icons.checklist_rounded,
  };

  String _tabTitle(GameConfigTab tab, AppStrings strings) => switch (tab) {
    GameConfigTab.performance => strings.text('Performance'),
    GameConfigTab.graphics => strings.text(
      widget.embedded ? 'Graphics' : 'Display & Graphics',
    ),
    GameConfigTab.controller => strings.text(
      widget.embedded ? 'Controller' : 'Controller & Gyro',
    ),
    GameConfigTab.summary => strings.text('Summary'),
  };

  Widget _buildBody(
    BuildContext context,
    WidgetRef? ref,
    _ResolvedView view,
    List<_DiffEntry> diffs,
    int focusedIndex,
  ) {
    final style = context.style;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    final scopeFocus = _scopeFocusIndex.clamp(0, _scopeIds.length - 1);
    return SingleChildScrollView(
      padding: style.settings.contentPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _keyedItem(
            0,
            _ScopeBar(
              scopeId: _scopeId,
              games: widget.games,
              diffCount: diffs.length,
              barFocused: focusedIndex == 0,
              focusedScopeIndex: scopeFocus,
              showFullscreen:
                  widget.embedded && widget.onOpenFullscreen != null,
              onSelectScope: (id) {
                _selectScope(id, focusIndex: 0);
                if (!_focusNode.hasFocus) _focusNode.requestFocus();
              },
              onOpenFullscreen: () => widget.onOpenFullscreen?.call(_scopeId),
            ),
          ),
          if (widget.embedded) ...[
            SizedBox(height: surfaces.consoleRowGap * 1.5),
            _keyedItem(
              1,
              ConsoleSegmentedControl<GameConfigTab>(
                value: _tab,
                focused: focusedIndex == 1,
                onTap: () => _setFocus(1),
                options: [
                  for (final tab in GameConfigTab.values)
                    ConsoleSegmentedOption(
                      value: tab,
                      label: tab == GameConfigTab.summary && diffs.isNotEmpty
                          ? '${_tabTitle(tab, strings)} (${diffs.length})'
                          : _tabTitle(tab, strings),
                    ),
                ],
                onChanged: (next) => _selectTab(next, focusIndex: 1),
              ),
            ),
          ],
          SizedBox(height: surfaces.consoleSectionGap),
          switch (_tab) {
            GameConfigTab.performance => _buildPerformanceTab(
              context,
              ref,
              view,
              focusedIndex,
            ),
            GameConfigTab.graphics => _buildGraphicsTab(
              context,
              ref,
              view,
              focusedIndex,
            ),
            GameConfigTab.controller => _buildControllerTab(
              context,
              ref,
              view,
              focusedIndex,
            ),
            GameConfigTab.summary => _buildSummaryTab(
              context,
              ref,
              diffs,
              focusedIndex,
            ),
          },
        ],
      ),
    );
  }

  Widget _withOverrideMarker(
    BuildContext context, {
    required bool modified,
    required String globalValue,
    required VoidCallback onReset,
    required Widget child,
  }) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    if (_isGlobal) return child;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.only(bottom: surfaces.consoleSmallGap),
          child: Row(
            children: [
              Text(
                strings.text(
                  modified
                      ? 'Modified for this game'
                      : 'Inherited from global profile',
                ),
                style: style.text.consoleTileStatus.copyWith(
                  color: modified ? colors.accent : colors.textSubtle,
                ),
              ),
              if (modified) ...[
                Text(
                  '  ·  ${strings.labelled('Global', globalValue)}',
                  style: style.text.consoleTileStatus,
                ),
                const Spacer(),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onReset,
                  child: Text(
                    strings.text('Restore'),
                    style: style.text.consoleTileStatus.copyWith(
                      color: colors.muted,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        child,
      ],
    );
  }

  Widget _buildPerformanceTab(
    BuildContext context,
    WidgetRef? ref,
    _ResolvedView view,
    int focusedIndex,
  ) {
    final surfaces = context.style.surfaces;
    final strings = context.launcher.strings;
    final appPerf = view.appPerf;
    final refreshSteps = view.refreshSteps;
    var nextIndex = 2;
    int takeIndex() => nextIndex++;
    final modeIdx = takeIndex();
    final tdpIdx = takeIndex();
    final fpsIdx = takeIndex();
    final refreshIdx = takeIndex();
    final manualGpuIdx = takeIndex();
    final gpuFreqIdx = view.effectiveManualGpuClock ? takeIndex() : -1;
    final cpuBoostIdx = takeIndex();
    final smtIdx = takeIndex();
    final vrsIdx = takeIndex();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConsoleSectionLabel(strings.text('Power and pacing')),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          modeIdx,
          _withOverrideMarker(
            context,
            modified:
                appPerf?.performanceProfile != null &&
                view.effectivePowerMode != view.globalPowerMode,
            globalValue: _powerModeLabel(view.globalPowerMode, strings),
            onReset: () =>
                _clearGamePerfFields(ref, const [PerfField.performanceProfile]),
            child: ConsoleSegmentedControl<String>(
              label: strings.text('Power mode'),
              value: view.effectivePowerMode,
              valueLabel: _powerModeLabel(view.effectivePowerMode, strings),
              focused: focusedIndex == modeIdx,
              onTap: () => _setFocus(modeIdx),
              options: [
                ConsoleSegmentedOption(
                  value: 'low-power',
                  label: strings.text('Eco'),
                ),
                ConsoleSegmentedOption(
                  value: 'balanced',
                  label: strings.text('Balanced'),
                ),
                ConsoleSegmentedOption(
                  value: 'performance',
                  label: strings.text('Perf'),
                ),
                ConsoleSegmentedOption(
                  value: customProfile,
                  label: strings.customModeShort,
                ),
              ],
              onChanged: (mode) {
                _setFocus(modeIdx);
                _applyPowerMode(ref, view, mode);
              },
            ),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          tdpIdx,
          _withOverrideMarker(
            context,
            modified:
                appPerf?.tdpWatts != null &&
                view.effectiveTdpWatts != view.globalTdpWatts,
            globalValue: '${view.globalTdpWatts} W',
            onReset: () =>
                _clearGamePerfFields(ref, const [PerfField.tdpWatts]),
            child: ConsoleSliderCard(
              label: strings.text('Power (TDP)'),
              value: view.effectiveTdpWatts.toDouble(),
              min: view.tdpMin.toDouble(),
              max: view.tdpMax.toDouble(),
              displayValue: '${view.effectiveTdpWatts} W',
              focused: focusedIndex == tdpIdx,
              onTap: () => _setFocus(tdpIdx),
              onChanged: (v) {
                _setFocus(tdpIdx);
                _setPerfFields(ref, [
                  (PerfField.performanceProfile, customProfile),
                  (
                    PerfField.tdpWatts,
                    v.round().clamp(view.tdpMin, view.tdpMax),
                  ),
                ]);
              },
            ),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          fpsIdx,
          _withOverrideMarker(
            context,
            modified:
                appPerf?.fpsLimit != null &&
                view.effectiveFpsLimit != view.globalFpsLimit,
            globalValue: _fpsLabel(view.globalFpsLimit, strings),
            onReset: () =>
                _clearGamePerfFields(ref, const [PerfField.fpsLimit]),
            child: ConsoleStepperRow(
              label: strings.text('FPS limit'),
              valueText: _fpsLabel(view.effectiveFpsLimit, strings),
              focused: focusedIndex == fpsIdx,
              onTap: () => _setFocus(fpsIdx),
              onPrev: () {
                _setFocus(fpsIdx);
                _stepInt(
                  _fpsSteps,
                  view.effectiveFpsLimit,
                  -1,
                  (v) => _setPerfFields(ref, [(PerfField.fpsLimit, v)]),
                );
              },
              onNext: () {
                _setFocus(fpsIdx);
                _stepInt(
                  _fpsSteps,
                  view.effectiveFpsLimit,
                  1,
                  (v) => _setPerfFields(ref, [(PerfField.fpsLimit, v)]),
                );
              },
            ),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          refreshIdx,
          _withOverrideMarker(
            context,
            modified:
                appPerf?.refreshRate != null &&
                view.effectiveRefreshHz != view.globalRefreshHz,
            globalValue: _refreshLabel(view.globalRefreshHz, strings),
            onReset: () =>
                _clearGamePerfFields(ref, const [PerfField.refreshRate]),
            child: ConsoleStepperRow(
              label: strings.text('Screen refresh rate'),
              valueText: _refreshLabel(view.effectiveRefreshHz, strings),
              focused: focusedIndex == refreshIdx,
              onTap: () => _setFocus(refreshIdx),
              onPrev: () {
                _setFocus(refreshIdx);
                _stepInt(
                  refreshSteps,
                  view.effectiveRefreshHz,
                  -1,
                  (v) => _setPerfFields(ref, [(PerfField.refreshRate, v)]),
                );
              },
              onNext: () {
                _setFocus(refreshIdx);
                _stepInt(
                  refreshSteps,
                  view.effectiveRefreshHz,
                  1,
                  (v) => _setPerfFields(ref, [(PerfField.refreshRate, v)]),
                );
              },
            ),
          ),
        ),
        SizedBox(height: surfaces.consoleSectionGap),
        ConsoleSectionLabel(strings.text('CPU and GPU')),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          manualGpuIdx,
          ConsoleToggleRow(
            label: strings.text('Manual GPU clock'),
            description: strings.text(
              'Locks the GPU clock to avoid fluctuations',
            ),
            checked: view.effectiveManualGpuClock,
            focused: focusedIndex == manualGpuIdx,
            onTap: () {
              _setFocus(manualGpuIdx);
              _toggleManualGpuClock(ref, view);
            },
          ),
        ),
        if (view.effectiveManualGpuClock) ...[
          SizedBox(height: surfaces.consoleRowGap),
          _keyedItem(
            gpuFreqIdx,
            ConsoleSliderCard(
              label: strings.text('GPU clock'),
              value: view.effectiveGpuClockMhz.toDouble(),
              min: view.gpuClockMin.toDouble(),
              max: view.gpuClockMax.toDouble(),
              displayValue: '${view.effectiveGpuClockMhz} MHz',
              focused: focusedIndex == gpuFreqIdx,
              onTap: () => _setFocus(gpuFreqIdx),
              onChanged: (v) {
                _setFocus(gpuFreqIdx);
                _setPerfFields(ref, [
                  (
                    PerfField.gpuClockMhz,
                    ((v / 50).round() * 50).clamp(
                      view.gpuClockMin,
                      view.gpuClockMax,
                    ),
                  ),
                ]);
              },
            ),
          ),
        ],
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          cpuBoostIdx,
          ConsoleToggleRow(
            label: strings.text('CPU Boost'),
            checked: view.effectiveCpuBoost,
            focused: focusedIndex == cpuBoostIdx,
            onTap: () {
              _setFocus(cpuBoostIdx);
              _setPerfFields(ref, [
                (PerfField.cpuBoost, !view.effectiveCpuBoost),
              ]);
            },
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          smtIdx,
          ConsoleToggleRow(
            label: strings.text('SMT (logical threads)'),
            checked: view.effectiveSmt,
            focused: focusedIndex == smtIdx,
            onTap: () {
              _setFocus(smtIdx);
              _setPerfFields(ref, [(PerfField.smtEnabled, !view.effectiveSmt)]);
            },
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          vrsIdx,
          ConsoleToggleRow(
            label: 'Half-Rate Shading',
            checked: view.effectiveHalfRateShading,
            focused: focusedIndex == vrsIdx,
            onTap: () {
              _setFocus(vrsIdx);
              _setPerfFields(ref, [
                (
                  PerfField.vrs,
                  view.effectiveHalfRateShading ? VrsMode.off : VrsMode.x2,
                ),
              ]);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildGraphicsTab(
    BuildContext context,
    WidgetRef? ref,
    _ResolvedView view,
    int focusedIndex,
  ) {
    final style = context.style;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    var nextIndex = 2;
    int takeIndex() => nextIndex++;
    final optiUpscalerIdx = takeIndex();
    final optiRatioIdx = takeIndex();
    final makoToggleIdx = takeIndex();
    final makoMultIdx = takeIndex();
    final scalingIdx = takeIndex();
    final sharpnessIdx = view.effectiveScalingMode == 'fsr' ? takeIndex() : -1;
    final statsIdx = takeIndex();
    final hdrIdx = takeIndex();
    final vibranceIdx = takeIndex();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConsoleCard(
          child: Row(
            children: [
              Icon(
                Icons.auto_awesome_outlined,
                size: surfaces.consoleIconSize,
                color: style.colors.accent,
              ),
              SizedBox(width: surfaces.consoleInlineGap),
              Expanded(
                child: Text(
                  'OptiScaler · '
                  '${_optiUpscalerLabel(view.effectiveOptiScalerUpscaler)} '
                  '${_optiRatioLabel(view.effectiveOptiScalerRatio, strings)}  →  '
                  'MAKO · '
                  '${view.effectiveMakoEnabled ? _makoOutputLabel(view.effectiveMakoMultiplier, strings) : 'Off'}',
                  style: style.text.consoleSubtitleMono.copyWith(
                    color: style.colors.accent,
                  ),
                ),
              ),
              Text(
                strings.text('Active pipeline'),
                style: style.text.consoleRowDescription,
              ),
            ],
          ),
        ),
        SizedBox(height: surfaces.consoleSectionGap),
        ConsoleSectionLabel(strings.text('OptiScaler (on launch)')),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          optiUpscalerIdx,
          _withOverrideMarker(
            context,
            modified:
                view.effectiveOptiScalerUpscaler !=
                view.globalOptiScalerUpscaler,
            globalValue: _optiUpscalerLabel(view.globalOptiScalerUpscaler),
            onReset: () => _clearGameEnhancements(ref, const [
              opti_mod.optiscalerUpscaler,
            ]),
            child: ConsoleSegmentedControl<String>(
              label: strings.text('Upscaler'),
              value: view.effectiveOptiScalerUpscaler,
              valueLabel: _optiUpscalerLabel(view.effectiveOptiScalerUpscaler),
              focused: focusedIndex == optiUpscalerIdx,
              onTap: () => _setFocus(optiUpscalerIdx),
              options: const [
                ConsoleSegmentedOption(value: 'auto', label: 'Auto'),
                ConsoleSegmentedOption(value: 'fsr31', label: 'FSR 3.1'),
                ConsoleSegmentedOption(value: 'xess', label: 'XeSS'),
                ConsoleSegmentedOption(value: 'dlss', label: 'DLSS'),
              ],
              onChanged: (v) {
                _setFocus(optiUpscalerIdx);
                _setEnhancements(ref, [(opti_mod.optiscalerUpscaler, v)]);
              },
            ),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          optiRatioIdx,
          _withOverrideMarker(
            context,
            modified:
                view.effectiveOptiScalerRatio != view.globalOptiScalerRatio,
            globalValue: _optiRatioLabel(view.globalOptiScalerRatio, strings),
            onReset: () =>
                _clearGameEnhancements(ref, const [opti_mod.optiscalerQuality]),
            child: ConsoleSegmentedControl<String>(
              label: strings.text('Resolution ratio'),
              value: view.effectiveOptiScalerRatio,
              valueLabel: _optiRatioLabel(
                view.effectiveOptiScalerRatio,
                strings,
              ),
              focused: focusedIndex == optiRatioIdx,
              onTap: () => _setFocus(optiRatioIdx),
              options: [
                const ConsoleSegmentedOption(value: 'auto', label: 'Auto'),
                ConsoleSegmentedOption(
                  value: '1.3',
                  label: strings.isFrench ? '1,3×' : '1.3×',
                ),
                ConsoleSegmentedOption(
                  value: '1.5',
                  label: strings.isFrench ? '1,5×' : '1.5×',
                ),
                ConsoleSegmentedOption(
                  value: '1.7',
                  label: strings.isFrench ? '1,7×' : '1.7×',
                ),
                ConsoleSegmentedOption(
                  value: '2.0',
                  label: strings.isFrench ? '2,0×' : '2.0×',
                ),
              ],
              onChanged: (v) {
                _setFocus(optiRatioIdx);
                _setEnhancements(ref, [(opti_mod.optiscalerQuality, v)]);
              },
            ),
          ),
        ),
        SizedBox(height: surfaces.consoleSectionGap),
        ConsoleSectionLabel(strings.text('MAKO (frame generation)')),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          makoToggleIdx,
          _withOverrideMarker(
            context,
            modified: view.effectiveMakoEnabled != view.globalMakoEnabled,
            globalValue: view.globalMakoEnabled ? 'On' : 'Off',
            onReset: () => _clearGameEnhancements(ref, const [
              mako_mod.makoLoad,
              mako_mod.makoOutput,
            ]),
            child: ConsoleToggleRow(
              label: strings.text('Enable MAKO'),
              description: strings.text(
                'Frame generation controlled live from the quick menu',
              ),
              checked: view.effectiveMakoEnabled,
              focused: focusedIndex == makoToggleIdx,
              onTap: () {
                _setFocus(makoToggleIdx);
                _toggleMako(ref, view);
              },
            ),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          makoMultIdx,
          ConsoleSegmentedControl<String>(
            label: strings.text('Multiplier'),
            value: view.effectiveMakoMultiplier,
            valueLabel: _makoOutputLabel(view.effectiveMakoMultiplier, strings),
            focused: focusedIndex == makoMultIdx,
            onTap: () => _setFocus(makoMultIdx),
            options: const [
              ConsoleSegmentedOption(value: 'off', label: 'Off'),
              ConsoleSegmentedOption(value: 'x2', label: '×2'),
              ConsoleSegmentedOption(value: 'x3', label: '×3'),
              ConsoleSegmentedOption(value: 'x4', label: '×4'),
            ],
            onChanged: (v) {
              _setFocus(makoMultIdx);
              _applyMakoMultiplier(ref, v);
            },
          ),
        ),
        SizedBox(height: surfaces.consoleSectionGap),
        ConsoleSectionLabel(strings.text('Overlay and colour')),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          scalingIdx,
          ConsoleSegmentedControl<String>(
            label: strings.text('Image filter'),
            value: view.effectiveScalingMode,
            focused: focusedIndex == scalingIdx,
            onTap: () => _setFocus(scalingIdx),
            options: [
              ConsoleSegmentedOption(
                value: 'linear',
                label: strings.text('Linear'),
              ),
              ConsoleSegmentedOption(
                value: 'sharp',
                label: strings.text('Sharp'),
              ),
              ConsoleSegmentedOption(
                value: 'integer',
                label: strings.text('Integer'),
              ),
              const ConsoleSegmentedOption(value: 'fsr', label: 'FSR'),
            ],
            onChanged: (v) {
              _setFocus(scalingIdx);
              _applyScalingMode(ref, v);
            },
          ),
        ),
        if (view.effectiveScalingMode == 'fsr') ...[
          SizedBox(height: surfaces.consoleRowGap),
          _keyedItem(
            sharpnessIdx,
            ConsoleSliderCard(
              label: strings.text('FSR sharpness'),
              value: view.effectiveFsrSharpness.toDouble(),
              max: DisplayPerfPort.maxSharpness.toDouble(),
              displayValue: '${view.effectiveFsrSharpness}',
              focused: focusedIndex == sharpnessIdx,
              onTap: () => _setFocus(sharpnessIdx),
              onChanged: (v) {
                _setFocus(sharpnessIdx);
                _setPerfFields(ref, [
                  (
                    PerfField.sharpness,
                    v.round().clamp(0, DisplayPerfPort.maxSharpness),
                  ),
                ]);
              },
            ),
          ),
        ],
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          statsIdx,
          ConsoleSegmentedControl<PerfOverlayLevel>(
            label: strings.text('Stats (MangoHud)'),
            value: view.effectiveStatsLevel,
            focused: focusedIndex == statsIdx,
            onTap: () => _setFocus(statsIdx),
            options: [
              const ConsoleSegmentedOption(
                value: PerfOverlayLevel.off,
                label: 'Off',
              ),
              ConsoleSegmentedOption(
                value: PerfOverlayLevel.fps,
                label: strings.isFrench ? 'IPS' : 'FPS',
              ),
              ConsoleSegmentedOption(
                value: PerfOverlayLevel.compact,
                label: strings.isFrench ? 'Moyen' : 'Medium',
              ),
              ConsoleSegmentedOption(
                value: PerfOverlayLevel.detail,
                label: strings.isFrench ? 'Complet' : 'Detailed',
              ),
            ],
            onChanged: (v) {
              _setFocus(statsIdx);
              _setPerfFields(ref, [(PerfField.perfOverlayLevel, v)]);
            },
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          hdrIdx,
          ConsoleToggleRow(
            label: 'HDR',
            checked: view.localCurrent.hdr,
            focused: focusedIndex == hdrIdx,
            onTap: () {
              _setFocus(hdrIdx);
              _updateLocal((b) => b.copyWith(hdr: !b.hdr));
            },
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          vibranceIdx,
          ConsoleSliderCard(
            label: strings.text('Colour vibrance'),
            value: view.localCurrent.vibrance.clamp(70, 140).toDouble(),
            min: 70,
            max: 140,
            displayValue: '${view.localCurrent.vibrance} %',
            focused: focusedIndex == vibranceIdx,
            onTap: () => _setFocus(vibranceIdx),
            onChanged: (v) {
              _setFocus(vibranceIdx);
              _updateLocal((b) => b.copyWith(vibrance: (v / 5).round() * 5));
            },
          ),
        ),
      ],
    );
  }

  Widget _buildControllerTab(
    BuildContext context,
    WidgetRef? ref,
    _ResolvedView view,
    int focusedIndex,
  ) {
    final surfaces = context.style.surfaces;
    final strings = context.launcher.strings;
    final gyro = view.effectiveGyro;
    final globalGyro = view.globalGyro;
    const padIdx = 2;
    const gyroModeIdx = 3;
    const gyroActIdx = 4;
    const gyroSensIdx = 5;
    const deadzoneIdx = 6;
    const paddleIdx = 7;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConsoleSectionLabel(strings.text('Virtual controller')),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          padIdx,
          _withOverrideMarker(
            context,
            modified:
                view.appCtrl?.targetGamepad != null &&
                view.effectiveTarget != view.globalTarget,
            globalValue: _gamepadLabel(view.globalTarget),
            onReset: () => _setTargetGamepad(ref, null),
            child: ConsoleSegmentedControl<GamepadTarget>(
              label: strings.text('Type exposed to the game'),
              value: view.effectiveTarget,
              valueLabel: _gamepadLabel(view.effectiveTarget),
              focused: focusedIndex == padIdx,
              onTap: () => _setFocus(padIdx),
              options: const [
                ConsoleSegmentedOption(
                  value: GamepadTarget.xb360,
                  label: 'Xbox 360',
                ),
                ConsoleSegmentedOption(
                  value: GamepadTarget.ds5,
                  label: 'DualSense (Gyro)',
                ),
              ],
              onChanged: (v) {
                _setFocus(padIdx);
                _setTargetGamepad(ref, v);
              },
            ),
          ),
        ),
        SizedBox(height: surfaces.consoleSectionGap),
        ConsoleSectionLabel(strings.text('Gyroscope')),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          gyroModeIdx,
          _withOverrideMarker(
            context,
            modified:
                view.appCtrl?.gyro != null && gyro.mode != globalGyro.mode,
            globalValue: _gyroModeLabel(globalGyro.mode, strings),
            onReset: () =>
                _resetGyroField(ref, view, (c, g) => c.copyWith(mode: g.mode)),
            child: ConsoleSegmentedControl<GyroMode>(
              label: strings.text('Gyro mode'),
              value: gyro.mode,
              focused: focusedIndex == gyroModeIdx,
              onTap: () => _setFocus(gyroModeIdx),
              options: [
                const ConsoleSegmentedOption(value: GyroMode.off, label: 'Off'),
                ConsoleSegmentedOption(
                  value: GyroMode.native,
                  label: strings.text('Native'),
                ),
                ConsoleSegmentedOption(
                  value: GyroMode.asMouse,
                  label: strings.text('Mouse'),
                ),
                ConsoleSegmentedOption(
                  value: GyroMode.asRightStick,
                  label: strings.isFrench ? 'Stick D' : 'R Stick',
                ),
              ],
              onChanged: (v) {
                _setFocus(gyroModeIdx);
                _setGyro(ref, gyro.copyWith(mode: v));
              },
            ),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          gyroActIdx,
          ConsoleSegmentedControl<GyroActivation>(
            label: strings.text('Activation'),
            value: gyro.activation,
            valueLabel: _gyroActivationLabel(gyro.activation, strings),
            focused: focusedIndex == gyroActIdx,
            onTap: () => _setFocus(gyroActIdx),
            options: [
              ConsoleSegmentedOption(
                value: GyroActivation.holdL2,
                label: strings.isFrench ? 'Visée L2' : 'Aim L2',
              ),
              ConsoleSegmentedOption(
                value: GyroActivation.holdPaddle,
                label: strings.text('Paddle'),
              ),
              ConsoleSegmentedOption(
                value: GyroActivation.always,
                label: strings.text('Always'),
              ),
            ],
            onChanged: (v) {
              _setFocus(gyroActIdx);
              _setGyro(ref, gyro.copyWith(activation: v));
            },
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          gyroSensIdx,
          ConsoleSliderCard(
            label: strings.text('Sensitivity'),
            value: gyro.sensitivityPercent
                .clamp(GyroConfig.minSensitivity, GyroConfig.maxSensitivity)
                .toDouble(),
            min: GyroConfig.minSensitivity.toDouble(),
            max: GyroConfig.maxSensitivity.toDouble(),
            displayValue: '${gyro.sensitivityPercent} %',
            focused: focusedIndex == gyroSensIdx,
            onTap: () => _setFocus(gyroSensIdx),
            onChanged: (v) {
              _setFocus(gyroSensIdx);
              _setGyro(
                ref,
                gyro.copyWith(
                  sensitivityPercent: ((v / 5).round() * 5).clamp(
                    GyroConfig.minSensitivity,
                    GyroConfig.maxSensitivity,
                  ),
                ),
              );
            },
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          deadzoneIdx,
          ConsoleSliderCard(
            label: strings.text('Stick deadzone'),
            value: view.localCurrent.stickDeadzone.clamp(0, 25).toDouble(),
            max: 25,
            displayValue: '${view.localCurrent.stickDeadzone} %',
            focused: focusedIndex == deadzoneIdx,
            onTap: () => _setFocus(deadzoneIdx),
            onChanged: (v) {
              _setFocus(deadzoneIdx);
              _updateLocal((b) => b.copyWith(stickDeadzone: v.round()));
            },
          ),
        ),
        SizedBox(height: surfaces.consoleSectionGap),
        ConsoleSectionLabel(strings.text('Back paddles (Legion Go / Deck)')),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          paddleIdx,
          ConsoleStepperRow(
            label: strings.text('Right paddle R4'),
            valueText: _paddleLabel(view.effectivePaddleR4, strings),
            focused: focusedIndex == paddleIdx,
            onTap: () => _setFocus(paddleIdx),
            onPrev: () {
              _setFocus(paddleIdx);
              _stepNullableString(
                _paddleSteps,
                view.effectivePaddleR4,
                -1,
                (v) => _setPaddleR4(ref, v),
              );
            },
            onNext: () {
              _setFocus(paddleIdx);
              _stepNullableString(
                _paddleSteps,
                view.effectivePaddleR4,
                1,
                (v) => _setPaddleR4(ref, v),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryTab(
    BuildContext context,
    WidgetRef? ref,
    List<_DiffEntry> diffs,
    int focusedIndex,
  ) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    final scope = _scopeLabel(strings);
    if (_isGlobal || diffs.isEmpty) {
      return ConsoleCard(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: surfaces.consoleSectionGap),
          child: Text(
            strings.text(
              _isGlobal
                  ? 'Select a game above to compare its overrides against the global profile.'
                  : 'This game fully inherits the global profile.',
            ),
            textAlign: TextAlign.center,
            style: style.text.consoleRowDescription,
          ),
        ),
      );
    }
    final resetAllIdx = 2 + diffs.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            ConsoleSectionLabel(
              strings.isFrench
                  ? 'Surcharges actives pour $scope'
                  : 'Active overrides for $scope',
            ),
            Text(
              strings.isFrench
                  ? '${diffs.length} modification${diffs.length > 1 ? 's' : ''}'
                  : '${diffs.length} change${diffs.length == 1 ? '' : 's'}',
              style: style.text.consoleRowDescription,
            ),
          ],
        ),
        SizedBox(height: surfaces.consoleRowGap),
        for (final (i, diff) in diffs.indexed)
          Padding(
            padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
            child: _keyedItem(
              2 + i,
              ConsoleCard(
                focused: focusedIndex == 2 + i,
                onTap: () => _setFocus(2 + i),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        diff.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.consoleRowLabel,
                      ),
                    ),
                    Text(
                      diff.globalValue,
                      style: style.text.consoleSubtitleMono,
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: surfaces.consoleInlineGap,
                      ),
                      child: Icon(
                        Icons.arrow_forward_rounded,
                        size: surfaces.consoleIconSize,
                        color: colors.textSubtle,
                      ),
                    ),
                    Text(diff.overrideValue, style: style.text.consoleValue),
                    SizedBox(width: surfaces.consoleInlineGap * 1.5),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        _setFocus(2 + i);
                        diff.onReset();
                      },
                      child: ConsoleCard(
                        padding: EdgeInsets.symmetric(
                          horizontal: surfaces.consoleInlineGap * 1.5,
                          vertical: surfaces.consoleSmallGap * 1.5,
                        ),
                        borderRadius: style.radii.borderSm,
                        child: Text(
                          strings.text('Restore'),
                          style: style.text.consoleTileStatus.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        SizedBox(height: surfaces.consoleSectionGap),
        ConsoleSectionLabel(
          strings.isFrench ? 'Réinitialisation' : strings.text('Reset'),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyedItem(
          resetAllIdx,
          ConsoleActionRow(
            label: strings.text('Reset all to global profile'),
            icon: Icons.restart_alt_rounded,
            destructive: true,
            focused: focusedIndex == resetAllIdx,
            onTap: () {
              _setFocus(resetAllIdx);
              _resetAllOverrides(ref);
            },
          ),
        ),
      ],
    );
  }

  void _stepChoice<T>(
    List<T> steps,
    T current,
    int delta,
    ValueChanged<T> apply,
  ) {
    final idx = steps.indexOf(current);
    final next = idx == -1 ? 0 : (idx + delta + steps.length) % steps.length;
    apply(steps[next]);
  }

  void _stepInt(
    List<int> steps,
    int current,
    int delta,
    ValueChanged<int> apply,
  ) {
    final idx = steps.indexOf(current);
    final next = idx == -1 ? 0 : (idx + delta).clamp(0, steps.length - 1);
    apply(steps[next]);
  }

  void _stepNullableString(
    List<String?> steps,
    String? current,
    int delta,
    ValueChanged<String?> apply,
  ) {
    final normalized = current?.isEmpty ?? true ? null : current!.toUpperCase();
    final idx = steps.indexOf(normalized);
    final next = idx == -1 ? 0 : (idx + delta).clamp(0, steps.length - 1);
    apply(steps[next]);
  }
}

class _ScopeBar extends StatelessWidget {
  const _ScopeBar({
    required this.scopeId,
    required this.games,
    required this.diffCount,
    required this.barFocused,
    required this.focusedScopeIndex,
    required this.showFullscreen,
    required this.onSelectScope,
    required this.onOpenFullscreen,
  });

  final String scopeId;
  final List<GameConfigScopeEntry> games;
  final int diffCount;
  final bool barFocused;
  final int focusedScopeIndex;
  final bool showFullscreen;
  final ValueChanged<String> onSelectScope;
  final VoidCallback onOpenFullscreen;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    return ConsoleCard(
      padding: EdgeInsets.symmetric(
        horizontal: surfaces.consoleInlineGap * 1.25,
        vertical: surfaces.consoleSmallGap * 1.75,
      ),
      child: Row(
        children: [
          _ScopePill(
            label: strings.text('Global (default)'),
            selected: scopeId == kGlobalGameScopeId,
            focused: barFocused && focusedScopeIndex == 0,
            onTap: () => onSelectScope(kGlobalGameScopeId),
          ),
          Container(
            width: style.settings.hairline,
            height: surfaces.consoleIconSize,
            margin: EdgeInsets.symmetric(horizontal: surfaces.consoleInlineGap),
            color: colors.divider,
          ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (i, game) in games.indexed) ...[
                    _ScopePill(
                      label: game.label,
                      selected: scopeId == game.id,
                      focused: barFocused && focusedScopeIndex == i + 1,
                      onTap: () => onSelectScope(game.id),
                    ),
                    SizedBox(width: surfaces.consoleSmallGap),
                  ],
                ],
              ),
            ),
          ),
          if (scopeId != kGlobalGameScopeId) ...[
            SizedBox(width: surfaces.consoleInlineGap),
            Text(
              strings.isFrench
                  ? '$diffCount surcharge${diffCount > 1 ? 's' : ''}'
                  : '$diffCount override${diffCount == 1 ? '' : 's'}',
              style: style.text.consoleSubtitleMono,
            ),
          ],
          if (showFullscreen) ...[
            SizedBox(width: surfaces.consoleInlineGap),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onOpenFullscreen,
              child: ConsoleCard(
                padding: EdgeInsets.symmetric(
                  horizontal: surfaces.consoleInlineGap * 1.25,
                  vertical: surfaces.consoleSmallGap * 1.5,
                ),
                borderRadius: style.radii.borderSm,
                child: Text(
                  strings.text('Full-screen view'),
                  style: style.text.consoleTileStatus.copyWith(
                    color: colors.onSurface,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ScopePill extends StatelessWidget {
  const _ScopePill({
    required this.label,
    required this.selected,
    required this.focused,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool focused;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: context.motion.fast,
        curve: context.motion.standard,
        padding: EdgeInsets.symmetric(
          horizontal: surfaces.consoleInlineGap * 1.5,
          vertical: surfaces.consoleSmallGap * 1.5,
        ),
        decoration: focused
            ? surfaces.consoleCard(
                focused: true,
                borderRadius: style.radii.borderSm,
                fill: selected ? colors.accent : Colors.transparent,
              )
            : surfaces.consoleSegment(selected: selected),
        child: Text(
          label,
          style: style.text.consoleSegmentLabel.copyWith(
            color: selected ? colors.accentOn : colors.segmentInactiveText,
          ),
        ),
      ),
    );
  }
}
