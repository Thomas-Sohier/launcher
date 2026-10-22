// UI state of the dock's Power menu: which action is highlighted, or `null`
// while the menu is closed. Pure and synchronous — the menu lives in the shared
// modal slot, the shell router owns the input, the service layer owns the
// system commands.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/features/power/models/power_menu_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// Selection of the Power menu; `null` means "closed".
final powerMenuProvider = Provider<PowerAction?>(
  (ref) => switch (ref.watch(modalProvider)) {
    PowerMenuState(:final selected) => selected,
    _ => null,
  },
);

/// The confirmation of a destructive action, or `null` while it is closed.
final powerConfirmProvider = Provider<PowerConfirmState?>(
  (ref) => switch (ref.watch(modalProvider)) {
    final PowerConfirmState state => state,
    _ => null,
  },
);
