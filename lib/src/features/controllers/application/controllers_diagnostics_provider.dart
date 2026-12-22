import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

/// État des entrées de la manette sélectionnée, alimenté par les événements
/// bruts sans faire dépendre le widget du backend Linux.
@immutable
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

enum ControllersErrorKind { accessDenied, deviceGone, device }

/// Erreur d'entrée typée : la présentation la traduit, [detail] reste brut.
@immutable
class ControllersError {
  const ControllersError(this.kind, this.detail);

  final ControllersErrorKind kind;
  final String detail;

  @override
  bool operator ==(Object other) =>
      other is ControllersError && other.kind == kind && other.detail == detail;

  @override
  int get hashCode => Object.hash(kind, detail);
}

final controllersErrorProvider =
    NotifierProvider<ControllersErrorNotifier, ControllersError?>(
      ControllersErrorNotifier.new,
    );

class ControllersErrorNotifier extends Notifier<ControllersError?> {
  @override
  ControllersError? build() {
    final service = ref.read(inputServiceProvider);
    final errors = service.onError.listen(report);
    // Le flux du service, pas un `ref.listen` sur les périphériques : Riverpod
    // met ce dernier en pause sans écouteur, et la liste rejouée à la reprise
    // effacerait une erreur plus récente qu'elle.
    final devices = service.onDevices.listen(_onDevices);
    ref.onDispose(() {
      errors.cancel();
      devices.cancel();
    });
    return null;
  }

  /// Efface l'erreur quand une manette répond et qu'aucune n'est en échec : un
  /// scan signale ses erreurs juste avant de publier la liste.
  void _onDevices(List<InputDeviceInfo> devices) {
    final pads = devices.where((device) => device.isGamepad);
    if (pads.any((pad) => pad.isConnected && pad.error == null) &&
        pads.every((pad) => pad.error == null)) {
      state = null;
    }
  }

  void report(Object error) {
    final detail = '$error';
    final lower = detail.toLowerCase();
    final kind = lower.contains('permission') || lower.contains('eacces')
        ? ControllersErrorKind.accessDenied
        : lower.contains('not found') || lower.contains('enoent')
        ? ControllersErrorKind.deviceGone
        : ControllersErrorKind.device;
    state = ControllersError(kind, detail);
  }
}
