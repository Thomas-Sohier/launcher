import 'package:flutter/foundation.dart';

import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// The Power menu while it is up: which action is highlighted.
@immutable
class PowerMenuState implements LauncherModal {
  const PowerMenuState([this.selected = PowerAction.sleep]);

  final PowerAction selected;

  /// Moves the highlight, wrapping at both ends like the other modal lists.
  PowerMenuState moved(int delta) {
    const order = PowerAction.values;
    final index =
        (order.indexOf(selected) + delta + order.length) % order.length;
    return PowerMenuState(order[index]);
  }

  @override
  bool operator ==(Object other) =>
      other is PowerMenuState && other.selected == selected;

  @override
  int get hashCode => selected.hashCode;
}
