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

  Future<void> setTarget(String? appId, GamepadTarget? target) => _thenApply(
    appId,
    appId == null
        ? _profiles.setGlobalTarget(target)
        : _profiles.setAppTarget(appId, target),
  );

  Future<void> setPaddle(String? appId, String paddle, String? target) =>
      _thenApply(
        appId,
        appId == null
            ? _profiles.setGlobalPaddle(paddle, target)
            : _profiles.setAppPaddle(appId, paddle, target),
      );

  Future<void> setGyro(String? appId, GyroConfig? config) => _thenApply(
    appId,
    appId == null
        ? _profiles.setGlobalGyro(config)
        : _profiles.setAppGyro(appId, config),
  );

  /// Next or previous mode from the effective one, wrapping.
  Future<void> cycleGyroMode(String? appId, int delta) {
    final gyro = _ref.read(controllerProfilesProvider).gyroFor(appId);
    const modes = GyroMode.values;
    final mode = modes[(gyro.mode.index + delta) % modes.length];
    return setGyro(appId, gyro.copyWith(mode: mode));
  }

  /// Pushes the profile in force: the running game's if [appId] is it, the
  /// default one when no game holds the controller.
  Future<void> apply(String? appId) async {
    final applier = _ref.read(controllerProfileApplierProvider);
    if (appId != null && applier.activeAppId == appId) {
      await applier.apply(appId);
    } else if (applier.activeAppId == null) {
      await applier.restoreHome();
    }
  }

  Future<void> _thenApply(String? appId, Future<void> saved) async {
    await saved;
    if (_ref.mounted) await apply(appId);
  }
}
