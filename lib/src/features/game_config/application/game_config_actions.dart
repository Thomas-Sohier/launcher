// What the game configuration changes: saved, applied at once where the scope
// is in force, and put back with a message when the system refuses.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_editor.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_machine.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_values.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_provider.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/async/latest_wins.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

final gameConfigActionsProvider = Provider(GameConfigActions.new);

typedef _FieldValues = Map<PerfField, Object?>;

/// Writes of one setting of one scope: a held direction or a dragged slider
/// sends the last value only, and a refusal goes back to the last value the
/// system took.
class _Edit {
  _Edit(Future<void> Function(_Edit edit, _FieldValues values) write) {
    writes = LatestWins((values) => write(this, values));
  }

  late final LatestWins<_FieldValues> writes;
  _FieldValues? latest;
  _FieldValues? confirmed;
}

class GameConfigActions {
  GameConfigActions(this._ref);

  final Ref _ref;
  final _edits = <(String?, PerfField), _Edit>{};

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
      case GameConfigPerfItem(:final field):
        await _saveFields(gameId, {field: value});
      case GameConfigGpuManualItem():
        await _saveFields(gameId, {
          PerfField.gpuClockMhz: value == true
              ? _currentGpuClock(values.machine)
              : null,
        });
      case GameConfigHdrItem():
        await _flipHdr();
      case GameConfigEnhancementItem(:final option):
        await _saveOption(gameId, option, value! as String);
      case GameConfigControllerTargetItem():
        await _setTarget(gameId, value as GamepadTarget?);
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
      case GameConfigUnavailableItem() ||
          GameConfigEnhancementStatusItem() ||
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
      case GameConfigPerfItem(:final field):
        await _saveFields(gameId, {field: null});
      case GameConfigGpuManualItem():
        await _saveFields(gameId, {PerfField.gpuClockMhz: null});
      case GameConfigEnhancementItem(:final option):
        await _saveOption(gameId, option, null);
      case GameConfigControllerTargetItem():
        await _setTarget(gameId, null);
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
          GameConfigUnavailableItem() ||
          GameConfigEnhancementStatusItem() ||
          GameConfigResetAllItem():
        break;
    }
  }

  /// Clears every override of the open game.
  Future<void> resetAll() async {
    final gameId = _values.game?.id;
    if (gameId == null) return;
    await _perf.resetApp(gameId);
    await _controllers.resetApp(gameId);
    if (!_ref.mounted) return;
    final failed = await _applyToGame(gameId);
    if (failed.isNotEmpty) _reportFields(failed);
    await _controller.apply(gameId);
    if (_ref.mounted) await _refreshEnhancements();
  }

  Future<void> togglePin(EnhancementOption option) =>
      _ref.read(settingsActionsProvider).toggleQuickPin(option);

  // --- Performance ----------------------------------------------------------

  /// The slider starts where the driver is, inside the range it reports.
  int? _currentGpuClock(GameConfigMachine machine) =>
      switch (machine.quick.gpuClock) {
        final gpu? => gpu.current.clamp(gpu.min, gpu.effectiveMax),
        null => null,
      };

  /// Sets [field] of the global profile from another page than the game
  /// configuration, with the same rollback and message.
  Future<void> setGlobalField(PerfField field, Object? value) =>
      _saveFields(null, {field: value});

  static PerfField _groupOf(PerfField field) =>
      field == PerfField.tdpWatts ? PerfField.performanceProfile : field;

  Future<void> _saveFields(String? gameId, _FieldValues values) async {
    final edit = _edits.putIfAbsent((
      gameId,
      _groupOf(values.keys.first),
    ), () => _Edit((edit, values) => _writeFields(edit, gameId, values)));
    final profiles = await _ref.read(perfProfilesProvider.future);
    if (!_ref.mounted) return;
    final saved = gameId == null ? profiles.global : profiles.apps[gameId];
    edit
      ..latest = values
      ..confirmed = {
        for (final field in values.keys) field: saved?.valueOf(field),
        ...?edit.confirmed,
      };
    await _storeFields(gameId, values);
    if (_ref.mounted) await edit.writes(values);
  }

  Future<void> _storeFields(String? gameId, _FieldValues values) async {
    for (final MapEntry(key: field, :value) in values.entries) {
      if (gameId == null) {
        await _perf.setGlobalField(field, value);
      } else if (value == null) {
        await _perf.clearGameField(gameId, field);
      } else {
        await _perf.setGameField(gameId, field, value);
      }
    }
  }

  Future<void> _writeFields(
    _Edit edit,
    String? gameId,
    _FieldValues values,
  ) async {
    if (!_ref.mounted) return;
    final failed = gameId == null
        ? await _applyAtHome(values)
        : await _applyToGame(
            gameId,
            fields: values.keys.toSet(),
            manualOverride: values.values.any((value) => value != null),
          );
    if (!_ref.mounted) return;
    if (failed.isEmpty) edit.confirmed = {...?edit.confirmed, ...values};
    // Another value is on its way: it decides.
    if (!identical(edit.latest, values)) return;
    final confirmed = edit.confirmed;
    edit.confirmed = null;
    if (failed.isEmpty) return;
    if (confirmed != null) await _storeFields(gameId, confirmed);
    _reportFields(failed);
  }

  /// The global profile is in force on the home, not over a game.
  Future<List<PerfField>> _applyAtHome(_FieldValues values) async {
    final lifecycle = _ref.read(appControllerProvider);
    if (lifecycle != null &&
        lifecycle.hasActive &&
        lifecycle.guideState != GuideSessionState.retained) {
      return const [];
    }
    final applier = _ref.read(perfProfileApplierProvider);
    // Setting the power switches to the custom mode by itself.
    final fields = values.containsKey(PerfField.tdpWatts)
        ? {PerfField.tdpWatts: values[PerfField.tdpWatts]}
        : values;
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

  Future<void> _flipHdr() async {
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
    final before = await _ref.read(perfProfilesProvider.future);
    if (gameId == null) {
      await _perf.setGlobalEnhancement(option.key, value ?? option.initial);
    } else if (value == null) {
      await _perf.clearGameEnhancement(gameId, option.key);
    } else {
      await _perf.setGameEnhancement(gameId, option.key, value);
    }
    if (!_ref.mounted) return;
    if (await _refreshEnhancements(option: option, gameId: gameId)) return;
    if (!_ref.mounted) return;
    final app = before.apps[gameId];
    if (gameId == null) {
      await _perf.setGlobal(before.global);
    } else if (app != null) {
      await _perf.setApp(gameId, app);
    } else {
      await _perf.resetApp(gameId);
    }
  }

  Future<bool> _refreshEnhancements({
    EnhancementOption? option,
    String? gameId,
  }) async {
    final session = _ref.read(enhancementSessionProvider);
    final loaded =
        option != null &&
        gameId != null &&
        session.isLoaded(enhancementOf(option), gameId);
    if (option != null && !option.live && !loaded) return true;
    try {
      await session.refresh();
      return true;
    } on EnhancementException catch (error) {
      if (_ref.mounted) _error(_strings.text(error.message));
      return false;
    }
  }

  // --- Controller -----------------------------------------------------------
  //
  // A refusal has already been said by the controller applier.

  Future<void> _setTarget(String? gameId, GamepadTarget? target) async {
    final before = _values.controllers.of(gameId).targetGamepad;
    if (await _controller.setTarget(gameId, target) || !_ref.mounted) return;
    await (gameId == null
        ? _controllers.setGlobalTarget(before)
        : _controllers.setAppTarget(gameId, before));
  }

  Future<void> _setPaddle(String? gameId, String paddle, String? button) async {
    final before = _values.controllers.of(gameId).paddleMappings[paddle];
    if (await _controller.setPaddle(gameId, paddle, button) || !_ref.mounted) {
      return;
    }
    await (gameId == null
        ? _controllers.setGlobalPaddle(paddle, before)
        : _controllers.setAppPaddle(gameId, paddle, before));
  }

  Future<void> _setGyro(String? gameId, GyroConfig? gyro) async {
    final before = _values.controllers.of(gameId).gyro;
    if (await _controller.setGyro(gameId, gyro) || !_ref.mounted) return;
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
