// UI state of the dock's Power menu: which action is highlighted, or `null`
// while the menu is closed. Pure and synchronous — the shell router owns the
// input, the service layer owns the system commands.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:switch_launcher/src/features/power/models/power_action.dart';

/// Selection of the Power menu; `null` means "closed".
final powerMenuProvider = NotifierProvider<PowerMenuNotifier, PowerAction?>(
  PowerMenuNotifier.new,
);

class PowerMenuNotifier extends Notifier<PowerAction?> {
  @override
  PowerAction? build() => null;

  void show([PowerAction choice = PowerAction.sleep]) => state = choice;

  void hide() => state = null;

  /// Moves the highlight, wrapping at both ends like the other modal lists.
  void move(int delta) {
    final current = state;
    if (current == null) return;
    const order = PowerAction.values;
    final index =
        (order.indexOf(current) + delta + order.length) % order.length;
    state = order[index];
  }
}
