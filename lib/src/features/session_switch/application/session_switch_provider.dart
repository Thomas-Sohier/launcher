// UI state of the "close the running software?" prompt: `null` means closed.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';

final sessionSwitchProvider =
    NotifierProvider<SessionSwitchNotifier, SessionSwitchState?>(
      SessionSwitchNotifier.new,
    );

class SessionSwitchNotifier extends Notifier<SessionSwitchState?> {
  @override
  SessionSwitchState? build() => null;

  void show({
    required CatalogApplication running,
    required CatalogApplication target,
  }) => state = SessionSwitchState(running: running, target: target);

  void hide() => state = null;

  /// Moves the highlight, wrapping at both ends like the other modal lists.
  void move(int delta) {
    final current = state;
    if (current == null) return;
    const order = SessionSwitchChoice.values;
    final index =
        (order.indexOf(current.selected) + delta + order.length) % order.length;
    state = current.copyWith(selected: order[index]);
  }
}
