// What the game configuration changes: saved, applied at once where the scope
// is in force, and put back with a message when the system refuses.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_editor.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_machine.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_values.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_settings.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/settings/application/settings_saver.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_provider.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/async/latest_wins.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

final gameConfigActionsProvider = Provider(GameConfigActions.new);

/// Writes of one setting of one scope: a held direction or a dragged slider
/// sends the last values only, and a refusal goes back to the last ones the
/// system took.
class _Edit {
  _Edit(
    this.generation,
    Future<void> Function(_Edit edit, PerfValues values) write,
  ) {
    writes = LatestWins((values) => write(this, values));
  }

  final int generation;
  late final LatestWins<PerfValues> writes;
  bool cancelled = false;
  PerfValues? latest;

  /// Asked while a write is under way, not yet handed to the system.
  PerfValues? queued;
  PerfValues? confirmed;

  /// The profile as it was before the writes being confirmed.
  GamePerfProfile? before;
}

class GameConfigActions {
  GameConfigActions(this._ref);

  final Ref _ref;
  final _edits = <(String?, PerfField), _Edit>{};
  final _generations = <String?, int>{};

  int _generationOf(String? gameId) => _generations[gameId] ?? 0;

  void _invalidateEdits(String gameId) {
    _generations[gameId] = _generationOf(gameId) + 1;
    _edits.removeWhere((key, edit) {
      if (key.$1 != gameId) return false;
      edit
        ..cancelled = true
        ..latest = null
        ..queued = null
        ..confirmed = null
        ..before = null;
      return true;
    });
  }

  AppStrings get _strings => _ref.read(stringsProvider);
  GameConfigValues get _values => _ref.read(gameConfigValuesProvider);
  PerfProfilesNotifier get _perf => _ref.read(perfProfilesProvider.notifier);
  ControllerProfileEditor get _controller =>
      _ref.read(controllerProfileEditorProvider);
  ControllerProfilesNotifier get _controllers =>
      _ref.read(controllerProfilesProvider.notifier);

  void _error(String message) =>
      _ref.read(toastProvider.notifier).error(message);

  /// Gives [item] one of the values its row offers.
  Future<void> setValue(GameConfigItem item, Object? value) async {
    final values = _values;
    final gameId = values.game?.id;
    switch (item) {
      case GameConfigPerfItem(field: PerfField.tdpWatts) when value != null:
        await _saveFields(gameId, {
          // The power is only free in the custom mode.
          if (values.effectivePerf.performanceProfile != customProfile &&
              values.machine.hasCustomMode)
            PerfField.performanceProfile: customProfile,
          PerfField.tdpWatts: value,
        });
      case GameConfigPerfItem(field: PerfField.gpuClockMhz) when value == null:
        await _saveFields(gameId, {
          PerfField.gpuClockMhz: null,
          PerfField.gpuClockMinMhz: null,
        });
      case GameConfigPerfItem(:final field):
        await _saveFields(gameId, _paced(values, field, value));
      case GameConfigGpuManualItem():
        await _saveFields(gameId, {
          PerfField.gpuClockMhz: value == true
              ? _currentGpuClock(values.machine)
              : null,
          if (value != true) PerfField.gpuClockMinMhz: null,
        });
      case GameConfigVramManualItem():
        final globalVramLimit = values.perf.activeGlobal.vramLimitMb;
        await _saveFields(gameId, {
          PerfField.vramLimitMb: value == true
              ? GamePerfProfile.defaultVramLimitMb
              : (!values.isGlobal &&
                        globalVramLimit != null &&
                        globalVramLimit > 0
                    ? 0
                    : null),
        });
      case GameConfigHdrItem():
        await _setHdr(value as bool?);
      case GameConfigEnhancementItem(:final option):
        await _saveOption(gameId, option, value! as String);
      case GameConfigControllerTargetItem():
        await _setTarget(gameId, value as GamepadTarget?);
      case GameConfigKeyboardNavItem():
        await _setKeyboardNav(gameId, value as bool?);
      case GameConfigGyroModeItem():
        await _setGyro(gameId, values.gyro.copyWith(mode: value! as GyroMode));
      case GameConfigGyroActivationItem():
        await _setGyro(
          gameId,
          values.gyro.copyWith(activation: value! as GyroActivation),
        );
      case GameConfigGyroSensitivityItem():
        await _setGyro(
          gameId,
          values.gyro.copyWith(sensitivityPercent: value! as int),
        );
      case GameConfigGyroInvertYItem():
        await _setGyro(gameId, values.gyro.copyWith(invertY: value! as bool));
      case GameConfigPaddleItem(:final paddle):
        await _setPaddle(gameId, paddle, value as String?);
      case GameConfigEnhancementStatusItem() ||
          GameConfigOverrideItem() ||
          GameConfigResetAllItem():
        break;
    }
  }

  /// The game follows the global profile again for [item].
  Future<void> reset(GameConfigItem item) async {
    final values = _values;
    final gameId = values.game?.id;
    if (gameId == null) return;
    switch (item) {
      case GameConfigPerfItem(field: PerfField.gpuClockMhz):
        await _saveFields(gameId, {
          PerfField.gpuClockMhz: null,
          PerfField.gpuClockMinMhz: null,
        });
      case GameConfigPerfItem(:final field):
        await _saveFields(gameId, _paced(values, field, null));
      case GameConfigGpuManualItem():
        await _saveFields(gameId, {
          PerfField.gpuClockMhz: null,
          PerfField.gpuClockMinMhz: null,
        });
      case GameConfigVramManualItem():
        await _saveFields(gameId, {PerfField.vramLimitMb: null});
      case GameConfigEnhancementItem(:final option):
        await _saveOption(gameId, option, null);
      case GameConfigControllerTargetItem():
        await _setTarget(gameId, null);
      case GameConfigKeyboardNavItem():
        await _setKeyboardNav(gameId, null);
      case GameConfigGyroModeItem():
        await _setGyro(gameId, null);
      case GameConfigGyroActivationItem():
        await _resetGyro(
          gameId,
          values,
          (own, global) => own.copyWith(activation: global.activation),
        );
      case GameConfigGyroSensitivityItem():
        await _resetGyro(
          gameId,
          values,
          (own, global) =>
              own.copyWith(sensitivityPercent: global.sensitivityPercent),
        );
      case GameConfigGyroInvertYItem():
        await _resetGyro(
          gameId,
          values,
          (own, global) => own.copyWith(invertY: global.invertY),
        );
      case GameConfigPaddleItem(:final paddle):
        await _setPaddle(gameId, paddle, null);
      case GameConfigOverrideItem(:final entry):
        await reset(entry.target);
      case GameConfigHdrItem() ||
          GameConfigEnhancementStatusItem() ||
          GameConfigResetAllItem():
        break;
    }
  }

  /// Clears every override of the open game.
  Future<void> resetAll() async {
    final gameId = _values.game?.id;
    if (gameId == null) return;
    _invalidateEdits(gameId);
    final saved = (await _ref.read(perfProfilesProvider.future)).apps[gameId];
    if (!_ref.mounted) return;
    if (saved != null && saved.hasLaunchOverrides) {
      await _perf.setApp(
        gameId,
        GamePerfProfile(
          enabled: saved.enabled,
          customRunner: saved.customRunner,
          customEnv: saved.customEnv,
        ),
      );
    } else if (saved != null) {
      await _perf.resetApp(gameId);
    }
    if (!_ref.mounted) return;
    await _controllers.resetApp(gameId);
    if (!_ref.mounted) return;
    final failed = await _applyToGame(gameId);
    if (!_ref.mounted) return;
    if (failed.isNotEmpty) _reportFields(failed);
    await _controller.apply(gameId);
    if (!_ref.mounted) return;
    try {
      await _target(gameId).refresh();
    } on EnhancementException catch (error) {
      if (_ref.mounted) _error(_strings.text(error.message));
    }
  }

  Future<void> togglePin(EnhancementOption option) =>
      _ref.read(settingsSaverProvider).toggleQuickPin(option);

  // --- Performance ----------------------------------------------------------

  /// The slider starts where the driver is, inside the range it reports.
  int? _currentGpuClock(GameConfigMachine machine) =>
      switch (machine.quick.gpuClock) {
        final gpu? => gpu.current.clamp(gpu.min, gpu.effectiveMax),
        null => null,
      };

  /// Sets [field] of the global profile from another page than the game
  /// configuration, with the same pairing, rollback and message.
  Future<void> setGlobalField(PerfField field, Object? value) async {
    final rates = _ref.read(perfMenuProvider).display.screenRates;
    final saved = (await _ref.read(perfProfilesProvider.future)).global;
    if (!_ref.mounted) return;
    await _saveFields(null, {
      ...pacedValues(field, value, screenRates: rates, saved: saved),
      if (field == PerfField.gpuClockMhz && value == null)
        PerfField.gpuClockMinMhz: null,
    });
  }

  /// A frame limit of the open scope brings its refresh rate, as in the quick
  /// menu.
  PerfValues _paced(GameConfigValues values, PerfField field, Object? value) =>
      pacedValues(
        field,
        value,
        screenRates: values.machine.display.screenRates,
        saved:
            (values.isGlobal
                ? values.perf.global
                : values.perf.apps[values.game!.id]) ??
            GamePerfProfile.empty,
      );

  /// Fields written together share their writes.
  static PerfField _groupOf(PerfField field) => switch (field) {
    PerfField.tdpWatts ||
    PerfField.tdpBoostCapped ||
    PerfField.tdpSpptWatts ||
    PerfField.tdpFpptWatts => PerfField.performanceProfile,
    PerfField.refreshRate => PerfField.fpsLimit,
    PerfField.gpuClockMinMhz => PerfField.gpuClockMhz,
    _ => field,
  };

  PerfTarget _target(String? gameId) =>
      _ref.read(perfSettingsProvider).target(gameId);

  Future<void> _saveFields(String? gameId, PerfValues values) async {
    final generation = _generationOf(gameId);
    final edit = _edits.putIfAbsent(
      (gameId, _groupOf(values.keys.first)),
      () => _Edit(
        generation,
        (edit, values) => _writeFields(edit, gameId, values),
      ),
    );
    final target = _target(gameId);
    final saved = await target.saved();
    if (!_ref.mounted ||
        edit.cancelled ||
        generation != _generationOf(gameId)) {
      return;
    }
    if (edit.confirmed == null) edit.before = saved;
    final queued = {...?edit.queued, ...values};
    edit
      ..queued = queued
      ..latest = queued
      ..confirmed = {
        for (final field in values.keys) field: saved?.valueOf(field),
        ...?edit.confirmed,
      };
    await target.store(values);
    if (!_ref.mounted ||
        edit.cancelled ||
        generation != _generationOf(gameId)) {
      return;
    }
    await edit.writes(queued);
  }

  Future<void> _writeFields(
    _Edit edit,
    String? gameId,
    PerfValues values,
  ) async {
    bool stale() =>
        !_ref.mounted ||
        edit.cancelled ||
        edit.generation != _generationOf(gameId);
    if (stale()) return;
    if (identical(values, edit.queued)) edit.queued = null;
    final failed = gameId == null
        ? await _applyAtHome(values)
        : await _applyToGame(
            gameId,
            fields: values.keys.toSet(),
            manualOverride: values.values.any((value) => value != null),
          );
    if (stale()) return;
    if (failed.isEmpty) edit.confirmed = {...?edit.confirmed, ...values};
    // Another value is on its way: it decides.
    if (!identical(edit.latest, values)) return;
    final confirmed = edit.confirmed;
    edit.confirmed = null;
    if (failed.isEmpty) return;
    if (confirmed != null) {
      await _target(gameId).restore(confirmed, before: edit.before);
      if (stale()) return;
    }
    _reportFields(failed);
  }

  /// The global profile is in force on the home, not over a game.
  Future<List<PerfField>> _applyAtHome(PerfValues values) async {
    final lifecycle = _ref.read(appControllerProvider);
    if (lifecycle != null &&
        lifecycle.hasActive &&
        lifecycle.guideState != GuideSessionState.retained) {
      return const [];
    }
    final applier = _ref.read(perfProfileApplierProvider);
    // Setting the power switches to the custom mode by itself; a preset mode
    // supersedes a stale queued power value.
    final profile = values[PerfField.performanceProfile];
    final hasPresetProfile =
        values.containsKey(PerfField.performanceProfile) &&
        profile != null &&
        profile != customProfile;
    final fields = !values.containsKey(PerfField.tdpWatts)
        ? values
        : hasPresetProfile
        ? ({...values}..remove(PerfField.tdpWatts))
        : ({...values}..remove(PerfField.performanceProfile));
    return [
      for (final MapEntry(key: field, :value) in fields.entries)
        ...await applier.applyHomeField(field, value),
    ];
  }

  Future<List<PerfField>> _applyToGame(
    String gameId, {
    Set<PerfField>? fields,
    bool manualOverride = false,
  }) async {
    final running = _ref.read(appControllerProvider)?.snapshot.applicationId;
    if (running != gameId) return const [];
    return _ref
        .read(perfProfileApplierProvider)
        .reapply(gameId, fields: fields, manualOverride: manualOverride);
  }

  void _reportFields(List<PerfField> failed) {
    if (!_ref.mounted) return;
    final labels = failed
        .map((field) => _strings.text(gameConfigFieldLabel(field)))
        .toSet()
        .join(', ');
    _error(_strings.labelled('Could not change the setting', labels));
  }

  // --- Graphics -------------------------------------------------------------

  Future<void> _setHdr(bool? on) async {
    final current = _ref.read(systemTogglesProvider).hdr;
    if (on != null && current is ToggleReady && current.on == on) return;
    try {
      await _ref.read(systemTogglesProvider.notifier).flip(SystemToggle.hdr);
    } on SystemToggleException catch (error) {
      if (!_ref.mounted) return;
      _error(_strings.labelled('HDR', _strings.text(error.message)));
    }
  }

  /// A null [value] gives the option back to the global profile.
  Future<void> _saveOption(
    String? gameId,
    EnhancementOption option,
    String? value,
  ) async {
    try {
      await _target(gameId).setEnhancement(option, value);
    } on EnhancementException catch (error) {
      if (_ref.mounted) _error(_strings.text(error.message));
    }
  }

  // --- Controller -----------------------------------------------------------
  //
  // A refusal has already been said by the controller applier.

  Future<void> _setTarget(String? gameId, GamepadTarget? target) =>
      _controller.setTarget(gameId, target);

  Future<void> _setKeyboardNav(String? gameId, bool? enabled) async {
    final loaded = await _controllers.loaded();
    if (!_ref.mounted) return;
    final before = loaded.of(gameId).keyboardNav;
    if (await _controller.setKeyboardNav(gameId, enabled) || !_ref.mounted) {
      return;
    }
    final kept = _ref.read(controllerProfilesProvider).of(gameId).keyboardNav;
    if (kept != enabled || enabled == before) return;
    await (gameId == null
        ? _controllers.setGlobalKeyboardNav(before)
        : _controllers.setAppKeyboardNav(gameId, before));
  }

  Future<void> _setPaddle(String? gameId, String paddle, String? button) async {
    final loaded = await _controllers.loaded();
    if (!_ref.mounted) return;
    final before = loaded.of(gameId).paddleMappings[paddle];
    if (await _controller.setPaddle(gameId, paddle, button) || !_ref.mounted) {
      return;
    }
    final kept = _ref
        .read(controllerProfilesProvider)
        .of(gameId)
        .paddleMappings[paddle];
    if (kept != button || button == before) return;
    await (gameId == null
        ? _controllers.setGlobalPaddle(paddle, before)
        : _controllers.setAppPaddle(gameId, paddle, before));
  }

  Future<void> _setGyro(String? gameId, GyroConfig? gyro) async {
    final loaded = await _controllers.loaded();
    if (!_ref.mounted) return;
    final before = loaded.of(gameId).gyro;
    if (await _controller.setGyro(gameId, gyro) || !_ref.mounted) return;
    final kept = _ref.read(controllerProfilesProvider).of(gameId).gyro;
    if (kept != gyro || gyro == before) return;
    await (gameId == null
        ? _controllers.setGlobalGyro(before)
        : _controllers.setAppGyro(gameId, before));
  }

  Future<void> _resetGyro(
    String gameId,
    GameConfigValues values,
    GyroConfig Function(GyroConfig own, GyroConfig global) change,
  ) {
    final global = values.globalGyro;
    final next = change(values.gyro, global);
    return _setGyro(gameId, next == global ? null : next);
  }
}
