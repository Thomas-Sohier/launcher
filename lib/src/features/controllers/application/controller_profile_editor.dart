// Controller profile edits made from the menus: saved, then applied at once.
// A null appId is the default profile.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';

final controllerProfileEditorProvider = Provider(ControllerProfileEditor.new);

class ControllerProfileEditor {
  ControllerProfileEditor(this._ref);

  final Ref _ref;

  ControllerProfilesNotifier get _profiles =>
      _ref.read(controllerProfilesProvider.notifier);

  /// False when the controller refused it, which has already been said: the
  /// former target is then saved back.
  Future<bool> setTarget(String? appId, GamepadTarget? target) async {
    final profiles = _profiles;
    final loaded = await profiles.loaded();
    if (!_ref.mounted) return true;
    final before =
        (appId == null ? loaded.global : loaded.forApp(appId)).targetGamepad;
    Future<void> save(GamepadTarget? target) => appId == null
        ? profiles.setGlobalTarget(target)
        : profiles.setAppTarget(appId, target);
    await save(target);
    if (!_ref.mounted || await apply(appId)) return true;
    // A file that refused the change has already put it back.
    final current = _ref.read(controllerProfilesProvider);
    final kept =
        (appId == null ? current.global : current.forApp(appId)).targetGamepad;
    if (kept == target && target != before) await save(before);
    return false;
  }

  Future<bool> setPaddle(String? appId, String paddle, String? target) =>
      _thenApply(
        appId,
        appId == null
            ? _profiles.setGlobalPaddle(paddle, target)
            : _profiles.setAppPaddle(appId, paddle, target),
      );

  Future<bool> setGyro(String? appId, GyroConfig? config) => _thenApply(
    appId,
    appId == null
        ? _profiles.setGlobalGyro(config)
        : _profiles.setAppGyro(appId, config),
  );

  // ignore: avoid_positional_boolean_parameters
  Future<bool> setKeyboardNav(String? appId, bool? enabled) => _thenApply(
    appId,
    appId == null
        ? _profiles.setGlobalKeyboardNav(enabled)
        : _profiles.setAppKeyboardNav(appId, enabled),
  );

  /// Next or previous mode from the effective one, wrapping.
  Future<void> cycleGyroMode(String? appId, int delta) {
    final gyro = _ref.read(controllerProfilesProvider).gyroFor(appId);
    const modes = GyroMode.values;
    final mode = modes[(gyro.mode.index + delta) % modes.length];
    return setGyro(appId, gyro.copyWith(mode: mode));
  }

  /// Pushes the profile in force: the running game's if [appId] is it, the
  /// default one when no game holds the controller. False when the controller
  /// refused it.
  Future<bool> apply(String? appId) async {
    final applier = _ref.read(controllerProfileApplierProvider);
    if (appId != null && applier.activeAppId == appId) {
      await applier.apply(appId);
      return !applier.lastWriteFailed;
    }
    if (applier.activeAppId == null) {
      await applier.restoreHome();
      return !applier.lastWriteFailed;
    }
    return true;
  }

  Future<bool> _thenApply(String? appId, Future<void> saved) async {
    await saved;
    return !_ref.mounted || await apply(appId);
  }
}
