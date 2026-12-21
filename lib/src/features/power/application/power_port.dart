// Contract of the dock's Power menu side effects.
//
// Nothing above this layer may know how a platform sleeps, reboots or shuts
// down: the menu, the shell router and the models talk to [PowerPort] only.
// Each platform gets one file next to this one, selected in
// `providers/power_providers.dart`. That is the whole cost of adding a target
// later; see AGENTS.md §Portabilité.

import 'dart:io';

import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/command_runner.dart';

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

/// Base for platforms driven by one fixed external command per action.
///
/// Implementations only declare [commandFor]; this class owns the injection
/// point and the shared failure contract, so every platform reports a refusal
/// the same way (non-zero exit, reason from stderr) and the shell can show one
/// translated toast.
abstract class CommandPower implements PowerPort {
  CommandPower({CommandRunner? runner}) : _run = runner ?? Process.run;

  final CommandRunner _run;

  /// argv for [action]; the first element is the executable. Fixed literals
  /// only — no shell, no user input concatenated.
  List<String> commandFor(PowerAction action);

  @override
  Future<void> execute(PowerAction action) async {
    final command = commandFor(action);
    Log.power.info('power ${action.name}: ${command.join(' ')}');
    try {
      await _run.checked(command);
    } on CommandException catch (error) {
      Log.power.warning('power ${action.name}: failed', error);
      throw PowerExecutionException(action, error.message);
    }
  }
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
