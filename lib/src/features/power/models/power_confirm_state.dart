// State of the "restart / power off?" prompt.
//
// The Power menu used to run the command on A: one press too many and the
// machine went down with the launcher, mid-session, no way back. Destructive
// actions now ask first. Pure and synchronous: the prompt lives in the shared
// modal slot, the shell owns the input, the service layer runs the command.

import 'package:flutter/foundation.dart';

import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// Rows of the prompt, in display order. Cancel comes first and is the
/// default: a double press of A must not power the machine off.
enum PowerConfirmChoice { cancel, confirm }

@immutable
class PowerConfirmState implements LauncherModal {
  const PowerConfirmState(
    this.action, {
    this.selected = PowerConfirmChoice.cancel,
  });

  /// The action waiting for a confirmation: [PowerAction.powerOff] or
  /// [PowerAction.restart]. Sleep is harmless and runs right away.
  final PowerAction action;

  final PowerConfirmChoice selected;

  /// The action the prompt is about, in the imperative: "Shut down?", etc.
  bool get isPowerOff => action == PowerAction.powerOff;

  /// Moves the highlight, wrapping at both ends like the other modal lists.
  PowerConfirmState moved(int delta) {
    const order = PowerConfirmChoice.values;
    final index =
        (order.indexOf(selected) + delta + order.length) % order.length;
    return PowerConfirmState(action, selected: order[index]);
  }

  @override
  bool operator ==(Object other) =>
      other is PowerConfirmState &&
      other.action == action &&
      other.selected == selected;

  @override
  int get hashCode => Object.hash(action, selected);
}
