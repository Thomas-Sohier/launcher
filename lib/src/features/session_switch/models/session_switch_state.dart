// State of the "close the running software?" prompt.
//
// A retained session leaves the home row navigable; A on another application
// asks first, like the console: only one application runs at a time, and
// closing the kept one loses its unsaved progress. Pure and synchronous: the
// prompt lives in the shared modal slot, the shell owns the input, the
// lifecycle owns closing and launching.

import 'package:flutter/foundation.dart';

import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// Rows of the prompt, in display order. Cancel comes first and is the
/// default: a double press of A must not throw a session away.
enum SessionSwitchChoice { cancel, close }

@immutable
class SessionSwitchState implements LauncherModal {
  const SessionSwitchState({
    required this.running,
    required this.target,
    this.selected = SessionSwitchChoice.cancel,
    this.back,
  });

  /// The retained application that would be closed.
  final CatalogApplication running;

  /// The application to start once [running] is closed.
  final CatalogApplication target;

  final SessionSwitchChoice selected;

  /// Modal to return to on Cancel or B (the Guide's "switch game" list); null
  /// closes the prompt.
  final LauncherModal? back;

  /// Moves the highlight, wrapping at both ends like the other modal lists.
  SessionSwitchState moved(int delta) {
    return copyWith(
      selected: cycleChoice(SessionSwitchChoice.values, selected, delta),
    );
  }

  SessionSwitchState copyWith({SessionSwitchChoice? selected}) =>
      SessionSwitchState(
        running: running,
        target: target,
        selected: selected ?? this.selected,
        back: back,
      );

  @override
  bool operator ==(Object other) =>
      other is SessionSwitchState &&
      other.running == running &&
      other.target == target &&
      other.selected == selected &&
      other.back == back;

  @override
  int get hashCode => Object.hash(running, target, selected, back);
}
