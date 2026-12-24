// Controller batteries of the status bar, Riverpod-wrapped.
//
// This is the *only* place that knows which battery backends exist. Adding a
// target: `<os>_controller_battery.dart` implementing `ControllerBatteryPort`,
// one branch below, its test on a fake tree.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_battery_port.dart';
import 'package:switch_launcher/src/features/controllers/application/legion_go_battery_parser.dart';
import 'package:switch_launcher/src/features/controllers/application/linux_controller_battery.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/stream_notifier.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';

ControllerBatteryPort platformControllerBattery() {
  if (Platform.isLinux) return LinuxControllerBattery();
  return const UnsupportedControllerBattery();
}

/// Factory of the default backend. `test/flutter_test_config.dart` swaps it
/// so widget tests never read the developer's controllers.
ControllerBatteryPort Function() createControllerBatteryPort =
    platformControllerBattery;

final controllerBatteryPortProvider = Provider<ControllerBatteryPort>(
  (_) => createControllerBatteryPort(),
);

final controllerBatteriesProvider =
    NotifierProvider.autoDispose<
      ControllerBatteriesNotifier,
      List<ControllerBattery>
    >(ControllerBatteriesNotifier.new);

({Map<String, ControllerBattery> attached, List<ControllerBattery> unmatched})
_matchBatteries(
  List<ControllerBattery> batteries,
  List<InputDeviceInfo> gamepads,
) {
  if (batteries.isEmpty) {
    return (attached: const {}, unmatched: const []);
  }
  if (gamepads.isEmpty) {
    return (
      attached: const {},
      unmatched: List<ControllerBattery>.unmodifiable(batteries),
    );
  }
  final byNode = {
    for (final battery in batteries)
      if (battery.inputNode case final node?) node: battery,
  };
  final attached = <String, ControllerBattery>{};
  final taken = <ControllerBattery>{};
  for (final gamepad in gamepads) {
    final node = p.basename(gamepad.eventPath);
    final battery =
        byNode[node] ??
        batteries
            .where((b) => !taken.contains(b) && b.name == gamepad.name)
            .firstOrNull;
    if (battery == null) continue;
    taken.add(battery);
    attached[gamepad.eventPath] = battery;
  }
  final unmatched = [
    for (final battery in batteries)
      if (!taken.contains(battery)) battery,
  ];
  return (attached: attached, unmatched: unmatched);
}

/// Battery of each connected controller, keyed by its
/// [InputDeviceInfo.eventPath].
///
/// A battery follows the input device its driver reports (`inputNode`); when
/// the backend cannot tell, a controller of the same name takes it. A wired
/// controller, or a driver without a power supply, simply has no entry.
final controllerBatteriesByDeviceProvider =
    Provider.autoDispose<Map<String, ControllerBattery>>((ref) {
      final batteries = ref.watch(controllerBatteriesProvider);
      final gamepads = ref.watch(connectedGamepadsProvider);
      if (batteries.isEmpty || gamepads.isEmpty) return ValueMap(const {});
      return ValueMap(_matchBatteries(batteries, gamepads).attached);
    });

/// Batteries reported by [controllerBatteriesProvider] that could not be
/// assigned to a specific [InputDeviceInfo.eventPath] (e.g. detachable left /
/// right controllers).
final unmatchedControllerBatteriesProvider =
    Provider.autoDispose<List<ControllerBattery>>((ref) {
      final batteries = ref.watch(controllerBatteriesProvider);
      final gamepads = ref.watch(connectedGamepadsProvider);
      return ValueList(_matchBatteries(batteries, gamepads).unmatched);
    });

/// Filters controller batteries for the Home status bar, footer and Quick Menu
/// strip:
/// - Always hides batteries flagged [ControllerBattery.isVirtual] (emulated
///   uinput / uhid targets such as InputPlumber's DualSense).
/// - Hides detachable controllers while they are docked and charging on the
///   console rails.
/// - Fallback: hides InputPlumber's emulated virtual controller battery by name
///   when detachable Legion Go controllers are present and sysfs metadata was
///   not available.
List<ControllerBattery> visibleControllerBatteries(
  List<ControllerBattery> batteries, {
  required bool inputPlumberPresent,
  required GamepadTarget targetGamepad,
}) {
  if (batteries.isEmpty) return const [];
  final hasLegion = batteries.any(
    (b) =>
        b.name == legionGoLeftControllerName ||
        b.name == legionGoRightControllerName,
  );
  final emulatedName = switch (targetGamepad) {
    GamepadTarget.ds5 =>
      'Sony Interactive Entertainment DualSense Wireless Controller',
    GamepadTarget.xb360 => 'Microsoft X-Box 360 pad',
  };
  return [
    for (final b in batteries)
      if (!b.isVirtual &&
          !(b.docked && b.charging) &&
          !(inputPlumberPresent && hasLegion && b.name == emulatedName))
        b,
  ];
}

/// Batteries shown on Home, Quick Menu and Guide status strips.
final visibleControllerBatteriesProvider =
    Provider.autoDispose<List<ControllerBattery>>((ref) {
      final batteries = ref.watch(controllerBatteriesProvider);
      final inputPlumberPresent = ref.watch(inputPlumberPresentProvider);
      final targetGamepad = ref.watch(
        settingsProvider.select((s) => s.targetGamepad),
      );
      return ValueList(
        visibleControllerBatteries(
          batteries,
          inputPlumberPresent: inputPlumberPresent,
          targetGamepad: targetGamepad,
        ),
      );
    });

/// The emptiest battery among all visible controller batteries, or null when
/// none reports one: the footer shows it next to the gamepad glyph.
final weakestControllerBatteryProvider =
    Provider.autoDispose<ControllerBattery?>((ref) {
      final batteries = ref.watch(visibleControllerBatteriesProvider);
      if (batteries.isEmpty) return null;
      return batteries.reduce((a, b) => b.fill < a.fill ? b : a);
    });

/// Follows [ControllerBatteryPort] while the status bar listens.
class ControllerBatteriesNotifier
    extends StreamFollowingNotifier<List<ControllerBattery>> {
  @override
  Stream<List<ControllerBattery>> Function() get source =>
      ref.watch(controllerBatteryPortProvider).watch;

  @override
  List<ControllerBattery> get initial => const [];
}
