// Controller profile capability (virtual gamepad target & back-paddle
// remapping), Riverpod-wrapped.
//
// Adapts [InputPlumberInputService] when active, otherwise falls back to
// [UnsupportedControllerProfile].

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_inputplumber/launcher_input_inputplumber.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_store.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

/// Adapts [InputPlumberInputService] to [ControllerProfilePort].
final class InputPlumberControllerProfile implements ControllerProfilePort {
  const InputPlumberControllerProfile(this._service);

  final InputPlumberInputService _service;

  @override
  bool get isSupported => true;

  @override
  Future<void> setTargetGamepad(GamepadTarget target) =>
      _service.setTargetGamepad(target.name);

  @override
  Future<void> setPaddleMappings(Map<String, String> mappings) =>
      _service.setPaddleMappings(mappings);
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

  Future<void> setGlobalTarget(GamepadTarget? target) =>
      _update((p) => p.withGlobal(p.global.withTarget(target)));

  Future<void> setAppTarget(String appId, GamepadTarget? target) =>
      _update((p) => p.withApp(appId, p.forApp(appId).withTarget(target)));

  Future<void> setGlobalPaddle(String paddle, String? target) =>
      _update((p) => p.withGlobal(p.global.withPaddle(paddle, target)));

  Future<void> setAppPaddle(String appId, String paddle, String? target) =>
      _update(
        (p) => p.withApp(appId, p.forApp(appId).withPaddle(paddle, target)),
      );

  Future<void> resetApp(String appId) => _update((p) => p.withoutApp(appId));

  Future<void> _update(
    ControllerProfiles Function(ControllerProfiles) change,
  ) async {
    _dirty = true;
    final next = change(state);
    state = next;
    await _persist(next);
  }

  Future<void> _persist(ControllerProfiles next) async {
    try {
      await _store.write(next);
    } on StoreException catch (e) {
      Log.input.warning('controller profiles not saved', e);
    }
  }
}

/// Applies per-game controller profiles when a session runs and restores the
/// global profile when returning home.
class ControllerProfileApplier {
  ControllerProfileApplier({
    required ControllerProfilePort Function() port,
    required Future<ControllerProfiles> Function() profiles,
    required GamepadTarget Function() defaultTarget,
  }) : _port = port,
       _profiles = profiles,
       _defaultTarget = defaultTarget;

  final ControllerProfilePort Function() _port;
  final Future<ControllerProfiles> Function() _profiles;
  final GamepadTarget Function() _defaultTarget;

  String? _activeAppId;

  /// Currently active game whose controller profile is applied, or `null` when
  /// on home.
  String? get activeAppId => _activeAppId;

  /// Applies the effective profile (`game` over `global` over `defaultTarget`)
  /// for [appId]. Best effort: logs warnings and never throws.
  Future<void> apply(String appId) async {
    _activeAppId = appId;
    final port = _port();
    if (!port.isSupported) return;
    final profiles = await _profiles();
    if (_activeAppId != appId) return;
    final fallback = _defaultTarget();
    final effective = profiles.effectiveFor(appId, defaultTarget: fallback);
    final target = effective.targetGamepad ?? fallback;
    await _pushTarget(port, target);
    await _pushPaddles(port, effective.paddleMappings);
  }

  /// Restores the global target (`global.targetGamepad ?? defaultTarget`) and
  /// global paddle mappings. Best effort: logs warnings and never throws.
  Future<void> restoreHome() async {
    _activeAppId = null;
    final port = _port();
    if (!port.isSupported) return;
    final profiles = await _profiles();
    if (_activeAppId != null) return;
    final fallback = _defaultTarget();
    final target = profiles.global.targetGamepad ?? fallback;
    await _pushTarget(port, target);
    await _pushPaddles(port, profiles.global.paddleMappings);
  }

  Future<void> _pushTarget(
    ControllerProfilePort port,
    GamepadTarget target,
  ) async {
    try {
      await port.setTargetGamepad(target);
    } on Object catch (error, st) {
      Log.input.warning(
        'Failed to switch virtual gamepad target to ${target.name}',
        error,
        st,
      );
    }
  }

  Future<void> _pushPaddles(
    ControllerProfilePort port,
    Map<String, String> mappings,
  ) async {
    try {
      await port.setPaddleMappings(mappings);
    } on Object catch (error, st) {
      Log.input.warning('Failed to apply back-paddle mappings', error, st);
    }
  }
}

final controllerProfileApplierProvider = Provider<ControllerProfileApplier>(
  (ref) => ControllerProfileApplier(
    port: () => ref.read(controllerProfilePortProvider),
    profiles: () => ref.read(controllerProfilesProvider.notifier).loaded(),
    defaultTarget: () => ref.read(settingsProvider).targetGamepad,
  ),
);

/// Keeps the active backend's virtual gamepad target synchronized with
/// `global.targetGamepad ?? settingsProvider.targetGamepad` when no game is
/// actively overriding it.
final controllerProfileSyncProvider = Provider<void>((ref) {
  final port = ref.watch(controllerProfilePortProvider);
  final defaultTarget = ref.watch(
    settingsProvider.select((s) => s.targetGamepad),
  );
  final globalTarget = ref.watch(
    controllerProfilesProvider.select((p) => p.global.targetGamepad),
  );
  if (!port.isSupported) return;
  final applier = ref.read(controllerProfileApplierProvider);
  if (applier.activeAppId != null) return;
  final target = globalTarget ?? defaultTarget;
  unawaited(
    port.setTargetGamepad(target).catchError((Object error, StackTrace st) {
      Log.input.warning(
        'Failed to switch virtual gamepad target to ${target.name}',
        error,
        st,
      );
    }),
  );
});
