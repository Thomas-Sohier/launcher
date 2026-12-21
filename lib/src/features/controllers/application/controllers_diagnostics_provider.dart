import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

/// État des entrées de la manette sélectionnée, alimenté par les événements
/// bruts sans faire dépendre le widget du backend Linux.
class ControllerInputSnapshot {
  const ControllerInputSnapshot({
    this.buttons = const <int>{},
    this.axes = const <int, int>{},
    this.lastActivity,
    this.guideDetected = false,
  });

  final Set<int> buttons;
  final Map<int, int> axes;
  final DateTime? lastActivity;
  final bool guideDetected;

  ControllerInputSnapshot apply(DeviceInputEvent input) {
    final event = input.event;
    final buttons = {...this.buttons};
    final axes = {...this.axes};
    if (event.isKey) {
      if (event.isRelease) {
        buttons.remove(event.code);
      } else if (event.isPress) {
        buttons.add(event.code);
      }
    } else if (event.isAbs) {
      axes[event.code] = event.value;
    }
    return ControllerInputSnapshot(
      buttons: buttons,
      axes: axes,
      lastActivity: input.timestamp,
      guideDetected: guideDetected || event.code == GamepadCode.btnMode,
    );
  }

  /// Egalité sur les entrées seules : [lastActivity] est volontairement exclue,
  /// un `abs` identique ne doit pas reconstruire l'écran de diagnostic.
  @override
  bool operator ==(Object other) =>
      other is ControllerInputSnapshot &&
      other.guideDetected == guideDetected &&
      setEquals(other.buttons, buttons) &&
      mapEquals(other.axes, axes);

  @override
  int get hashCode => Object.hash(
    guideDetected,
    Object.hashAllUnordered(buttons),
    Object.hashAllUnordered(axes.entries.map((e) => (e.key, e.value))),
  );
}

final controllersInputProvider =
    NotifierProvider.autoDispose<
      ControllersInputNotifier,
      Map<String, ControllerInputSnapshot>
    >(ControllersInputNotifier.new);

class ControllersInputNotifier
    extends Notifier<Map<String, ControllerInputSnapshot>> {
  StreamSubscription<DeviceInputEvent>? _subscription;

  @override
  Map<String, ControllerInputSnapshot> build() {
    _subscription = ref.read(inputServiceProvider).onInput.listen(_onInput);
    ref.onDispose(() => _subscription?.cancel());
    return const {};
  }

  void _onInput(DeviceInputEvent input) {
    final previous = state[input.eventPath] ?? const ControllerInputSnapshot();
    final next = previous.apply(input);
    if (state.containsKey(input.eventPath) && next == previous) return;
    state = {...state, input.eventPath: next};
  }
}

/// Snapshot d'une seule manette : seul le widget qui l'observe se reconstruit
/// quand ses entrées changent (pas la page, ni les autres manettes).
final controllersInputForProvider = Provider.autoDispose
    .family<ControllerInputSnapshot?, String>(
      (ref, eventPath) =>
          ref.watch(controllersInputProvider.select((m) => m[eventPath])),
    );

final controllersErrorProvider =
    NotifierProvider<ControllersErrorNotifier, String?>(
      ControllersErrorNotifier.new,
    );

class ControllersErrorNotifier extends Notifier<String?> {
  StreamSubscription<String>? _subscription;

  @override
  String? build() {
    _subscription = ref.read(inputServiceProvider).onError.listen((error) {
      state = _friendlyError(error);
    });
    ref.onDispose(() => _subscription?.cancel());
    return null;
  }

  void report(Object error) => state = _friendlyError('$error');

  String _friendlyError(String error) {
    final lower = error.toLowerCase();
    if (lower.contains('permission') || lower.contains('eacces')) {
      return 'Controller access denied. Add your user to the "input" group, then log in again.\n$error';
    }
    if (lower.contains('not found') || lower.contains('enoent')) {
      return 'The controller device disappeared or its driver is unavailable.\n$error';
    }
    return 'Input device error. Check the controller driver (xpadneo on Linux).\n$error';
  }
}
