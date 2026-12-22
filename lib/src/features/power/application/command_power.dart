// What the platforms driven by external commands share; see `power_port.dart`.

import 'dart:io';

import 'package:switch_launcher/src/features/power/application/power_port.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/command_runner.dart';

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
