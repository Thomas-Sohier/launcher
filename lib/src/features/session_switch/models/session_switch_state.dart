// State of the "close the running software?" prompt.
//
// A retained session leaves the home row navigable; A on another application
// asks first, like the console: only one application runs at a time, and
// closing the kept one loses its unsaved progress. Pure and synchronous: the
// shell owns the input, the lifecycle owns closing and launching.

import 'package:flutter/foundation.dart';

import 'package:switch_launcher/src/catalog/catalog_application.dart';

/// Rows of the prompt, in display order. Cancel comes first and is the
/// default: a double press of A must not throw a session away.
enum SessionSwitchChoice { cancel, close }

@immutable
class SessionSwitchState {
  const SessionSwitchState({
    required this.running,
    required this.target,
    this.selected = SessionSwitchChoice.cancel,
  });

  /// The retained application that would be closed.
  final CatalogApplication running;

  /// The application to start once [running] is closed.
  final CatalogApplication target;

  final SessionSwitchChoice selected;

  SessionSwitchState copyWith({SessionSwitchChoice? selected}) =>
      SessionSwitchState(
        running: running,
        target: target,
        selected: selected ?? this.selected,
      );
}
