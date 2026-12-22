// Contract of the dock's Power menu side effects.
//
// Nothing above this layer may know how a platform sleeps, reboots or shuts
// down: the menu, the shell router and the models talk to [PowerPort] only.
// Each platform gets one file next to this one, selected in
// `providers/power_providers.dart`. That is the whole cost of adding a target
// later; see AGENTS.md §Portabilité.

import 'package:switch_launcher/src/features/power/models/power_action.dart';

/// A power command that could not be run or was refused by the system.
class PowerExecutionException implements Exception {
  const PowerExecutionException(this.action, this.message);

  final PowerAction action;
  final String message;

  @override
  String toString() => message;
}

/// Side effect of one power action on the host platform.
abstract interface class PowerPort {
  Future<void> execute(PowerAction action);
}

/// Inert backend for platforms without an implementation yet.
///
/// The menu still opens and lists its entries; confirming reports a clear,
/// translated message instead of crashing or silently doing nothing.
class UnsupportedPower implements PowerPort {
  const UnsupportedPower();

  @override
  Future<void> execute(PowerAction action) async =>
      throw PowerExecutionException(
        action,
        'Power actions are not implemented on this platform',
      );
}
