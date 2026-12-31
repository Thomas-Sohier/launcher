// Controller profile capability (virtual gamepad target & back-paddle
// remapping), Riverpod-wrapped.
//
// Adapts [InputPlumberInputService] when active, otherwise falls back to
// [UnsupportedControllerProfile].

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_inputplumber/launcher_input_inputplumber.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_store.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/async/latest_wins.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

/// Adapts [InputPlumberInputService] to [ControllerProfilePort].
final class InputPlumberControllerProfile implements ControllerProfilePort {
  const InputPlumberControllerProfile(this._service);

  final InputPlumberInputService _service;

  @override
  bool get isSupported => true;

  /// InputPlumber 0.86.1 `DeviceProfile` v1 lacks activation triggers, Y-axis
  /// inversion, and right-stick sensitivity (only mouse `speed_pps` works).
  @override
  GyroFallbackCapabilities get gyroCapabilities =>
      const GyroFallbackCapabilities(
        supportsActivation: false,
        supportsInvertY: false,
        supportsStickSensitivity: false,
      );

  @override
  Future<void> setTargetGamepad(GamepadTarget target) =>
      _service.setTargetGamepad(target.name);

  @override
  Future<void> setPaddleMappings(Map<String, String> mappings) =>
      _service.setPaddleMappings(mappings);

  @override
  Future<void> setGyroConfig(GyroConfig config) =>
      _service.setGyroFallback(_toInputPlumberGyroFallback(config));

  @override
  Future<void> setKeyboardNav(bool enabled) => _service.setKeyboardNav(enabled);

  static InputPlumberGyroFallback? _toInputPlumberGyroFallback(
    GyroConfig config,
  ) {
    final mode = switch (config.mode) {
      GyroMode.off || GyroMode.native => null,
      GyroMode.asMouse => 'mouse',
      GyroMode.asRightStick => 'right_stick',
    };
    if (mode == null) return null;
    final activation = switch (config.activation) {
      GyroActivation.always => 'always',
      GyroActivation.holdL2 => 'LeftTrigger',
      GyroActivation.holdL1 => 'LeftBumper',
      GyroActivation.holdPaddle => 'LeftPaddle1',
      GyroActivation.toggle => 'toggle',
    };
    return InputPlumberGyroFallback(
      mode: mode,
      activation: activation,
      sensitivity: config.sensitivityPercent / 100.0,
      invertY: config.invertY,
    );
  }
}

ControllerProfilePort _adaptInputService(InputService service) {
  if (service is InputPlumberInputService) {
    return InputPlumberControllerProfile(service);
  }
  if (service is HybridInputService) {
    final primary = service.primary;
    if (primary is InputPlumberInputService) {
      return InputPlumberControllerProfile(primary);
    }
  }
  return const UnsupportedControllerProfile();
}

/// Active [ControllerProfilePort], derived from [inputServiceProvider].
final controllerProfilePortProvider = Provider<ControllerProfilePort>(
  (ref) => _adaptInputService(ref.watch(inputServiceProvider)),
);

/// Persistent store for global and per-game controller profiles.
final controllerProfileStoreProvider = Provider<ControllerProfileStore>(
  (_) => ControllerProfileStore.createDefault(),
);

/// Global and per-game controller profiles; loads asynchronously from
/// [controllerProfileStoreProvider] and persists every mutation.
final controllerProfilesProvider =
    NotifierProvider<ControllerProfilesNotifier, ControllerProfiles>(
      ControllerProfilesNotifier.new,
    );

class ControllerProfilesNotifier extends Notifier<ControllerProfiles> {
  late ControllerProfileStore _store;
  Future<ControllerProfiles>? _loadFuture;
  bool _dirty = false;

  @override
  ControllerProfiles build() {
    _store = ref.read(controllerProfileStoreProvider);
    _dirty = false;
    final future = _load();
    _loadFuture = future;
    unawaited(future);
    return ControllerProfiles.empty;
  }

  /// Completes with the initial profiles loaded from the store (or the latest
  /// in-memory state if a mutation happened before loading finished).
  Future<ControllerProfiles> loaded() async {
    final pending = _loadFuture;
    if (pending != null) {
      return pending;
    }
    return state;
  }

  Future<ControllerProfiles> _load() async {
    try {
      final fromStore = await _store.read();
      if (!ref.mounted) return _dirty ? state : fromStore;
      if (!_dirty) {
        state = fromStore;
      }
      return state;
    } finally {
      _loadFuture = null;
    }
  }

  Future<bool> setGlobalTarget(GamepadTarget? target) =>
      _update((p) => p.withGlobal(p.global.withTarget(target)));

  Future<void> setAppTarget(String appId, GamepadTarget? target) =>
      _update((p) => p.withApp(appId, p.forApp(appId).withTarget(target)));

  Future<void> setGlobalPaddle(String paddle, String? target) =>
      _update((p) => p.withGlobal(p.global.withPaddle(paddle, target)));

  Future<void> setAppPaddle(String appId, String paddle, String? target) =>
      _update(
        (p) => p.withApp(appId, p.forApp(appId).withPaddle(paddle, target)),
      );

  Future<void> setGlobalGyro(GyroConfig? config) =>
      _update((p) => p.withGlobal(p.global.withGyro(config)));

  Future<void> setAppGyro(String appId, GyroConfig? config) =>
      _update((p) => p.withApp(appId, p.forApp(appId).withGyro(config)));

  // ignore: avoid_positional_boolean_parameters
  Future<void> setGlobalKeyboardNav(bool? enabled) =>
      _update((p) => p.withGlobal(p.global.withKeyboardNav(enabled)));

  // ignore: avoid_positional_boolean_parameters
  Future<void> setAppKeyboardNav(String appId, bool? enabled) => _update(
    (p) => p.withApp(appId, p.forApp(appId).withKeyboardNav(enabled)),
  );

  Future<void> resetApp(String appId) => _update((p) => p.withoutApp(appId));

  Future<bool> _update(
    ControllerProfiles Function(ControllerProfiles) change,
  ) async {
    _dirty = true;
    final before = state;
    final next = change(before);
    state = next;
    final saved = await _persist(next);
    // Nothing shows a value the file does not hold, unless another edit is
    // already on top of it.
    if (!saved && ref.mounted && identical(state, next)) state = before;
    return saved;
  }

  Future<bool> _persist(ControllerProfiles next) async {
    try {
      await _store.write(next);
      return true;
    } on StoreException catch (e) {
      Log.input.warning('controller profiles not saved', e);
      if (ref.mounted) {
        final strings = ref.read(stringsProvider);
        ref
            .read(toastProvider.notifier)
            .error(strings.labelled('Could not save controller profiles', e));
      }
      return false;
    }
  }
}

/// The only writer of the [ControllerProfilePort]: the running game's profile,
/// or the global one at home. Writes are serialized and the latest request
/// wins, so a slow home write cannot land after a game's.
class ControllerProfileApplier {
  ControllerProfileApplier({
    required ControllerProfilePort Function() port,
    required Future<ControllerProfiles> Function() profiles,
    required GamepadTarget Function() defaultTarget,
    void Function(String label, Object error)? onError,
  }) : _port = port,
       _profiles = profiles,
       _defaultTarget = defaultTarget,
       _onError = onError;

  final ControllerProfilePort Function() _port;
  final Future<ControllerProfiles> Function() _profiles;
  final GamepadTarget Function() _defaultTarget;
  final void Function(String label, Object error)? _onError;

  /// The requested profile: a game's id, or `null` for home.
  String? _activeAppId;

  // What the port holds. `null` = unknown, so the next request writes it.
  GamepadTarget? _appliedTarget;
  Map<String, String>? _appliedPaddles;
  GyroConfig? _appliedGyro;
  bool? _appliedKeyboardNav;

  late final _writes = LatestWins<String?>(_write);

  /// Whether the last write left the controller without what was asked.
  bool get lastWriteFailed => _lastWriteFailed;
  bool _lastWriteFailed = false;

  /// Currently active game whose controller profile is applied, or `null` when
  /// on home.
  String? get activeAppId => _activeAppId;

  /// Applies the effective profile (`game` over `global` over `defaultTarget`)
  /// for [appId], skipping D-Bus calls for fields that already match what was
  /// pushed. Best effort: logs warnings and never throws.
  Future<void> apply(String appId) => _request(appId);

  /// Restores the global target (`global.targetGamepad ?? defaultTarget`),
  /// global paddle mappings, and global gyro config. Best effort: logs
  /// warnings and never throws.
  Future<void> restoreHome() => _request(null);

  /// [restoreHome] after a change of the defaults; a running game keeps its
  /// own profile.
  Future<void> refreshHome() async {
    if (_activeAppId == null) await restoreHome();
  }

  Future<void> _request(String? appId) {
    _activeAppId = appId;
    return _writes(appId);
  }

  Future<void> _write(String? appId) async {
    final port = _port();
    if (!port.isSupported) return;
    final profiles = await _profiles();
    // Superseded while loading: the queued request writes instead.
    if (_activeAppId != appId) return;
    _lastWriteFailed = false;
    final fallback = _defaultTarget();
    final profile = appId == null
        ? profiles.global
        : profiles.effectiveFor(appId, defaultTarget: fallback);
    final target = profile.targetGamepad ?? fallback;
    final paddles = profile.paddleMappings;
    final gyro = profiles.gyroFor(appId);
    final keyboardNav = profiles.keyboardNavFor(appId);

    if (_appliedTarget != target) {
      _appliedTarget = null;
      if (await _attempt(
        () => port.setTargetGamepad(target),
        'Failed to switch virtual gamepad target to ${target.name}',
        'Could not switch virtual controller',
      )) {
        _appliedTarget = target;
      }
    }
    if (!mapEquals(_appliedPaddles, paddles)) {
      _appliedPaddles = null;
      if (await _attempt(
        () => port.setPaddleMappings(paddles),
        'Failed to apply back-paddle mappings',
        'Could not apply back-paddle mappings',
      )) {
        _appliedPaddles = Map<String, String>.unmodifiable(paddles);
      }
    }
    if (_appliedGyro != gyro) {
      _appliedGyro = null;
      if (await _attempt(
        () => port.setGyroConfig(gyro),
        'Failed to apply gyro config (${gyro.mode.name})',
        'Could not apply gyro settings',
      )) {
        _appliedGyro = gyro;
      }
    }
    if (_appliedKeyboardNav != keyboardNav) {
      _appliedKeyboardNav = null;
      if (await _attempt(
        () => port.setKeyboardNav(keyboardNav),
        'Failed to apply keyboard navigation ($keyboardNav)',
        'Could not apply keyboard navigation',
      )) {
        _appliedKeyboardNav = keyboardNav;
      }
    }
  }

  Future<bool> _attempt(
    Future<void> Function() write,
    String failure,
    String errorLabel,
  ) async {
    try {
      await write();
      return true;
    } on Object catch (error, st) {
      Log.input.warning(failure, error, st);
      _lastWriteFailed = true;
      _onError?.call(errorLabel, error);
      return false;
    }
  }
}

final controllerProfileApplierProvider = Provider<ControllerProfileApplier>(
  (ref) => ControllerProfileApplier(
    port: () => ref.read(controllerProfilePortProvider),
    profiles: () => ref.read(controllerProfilesProvider.notifier).loaded(),
    defaultTarget: () => ref.read(settingsProvider).targetGamepad,
    onError: (label, error) {
      if (!ref.mounted) return;
      final strings = ref.read(stringsProvider);
      ref.read(toastProvider.notifier).error(strings.labelled(label, error));
    },
  ),
);

/// Effective global virtual controller target: the override in
/// `controller_profiles.json` when set, otherwise `config.toml`'s legacy
/// `target_gamepad`.
final globalTargetGamepadProvider = Provider<GamepadTarget>((ref) {
  final global = ref.watch(
    controllerProfilesProvider.select((p) => p.global.targetGamepad),
  );
  final legacy = ref.watch(settingsProvider.select((s) => s.targetGamepad));
  return global ?? legacy;
});

/// Re-applies the home profile when the backend, the default target or the
/// global profile changes.
final controllerProfileSyncProvider = Provider<void>((ref) {
  ref
    ..watch(controllerProfilePortProvider)
    ..watch(settingsProvider.select((s) => s.targetGamepad))
    ..watch(controllerProfilesProvider.select((p) => p.global));
  unawaited(ref.read(controllerProfileApplierProvider).refreshHome());
});
