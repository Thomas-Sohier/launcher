// State of the tile Options menu (X on a home tile).
//
// Pure and synchronous: the notifier only holds the highlighted row and whether
// the read-only details panel replaced the list. The shell owns input routing,
// the settings layer owns persistence, the lifecycle owns closing the app.

import 'package:flutter/foundation.dart';

import 'package:switch_launcher/src/catalog/catalog_application.dart';

/// Rows of the Options menu, in display order.
enum OptionsRow {
  /// Read-only view: source, type, profile, command and identifier.
  details,

  /// Hides the tile from the home list (`hidden_entries` in the config).
  remove,

  /// Closes the application when it is the running one.
  close,
}

@immutable
class OptionsMenuState {
  const OptionsMenuState({
    required this.node,
    required this.canClose,
    this.selected = OptionsRow.details,
    this.detailsVisible = false,
  });

  /// Snapshot of the tile the menu was opened on, so a catalogue refresh
  /// cannot pull the ground from under the menu.
  final CatalogApplication node;

  /// True when this very application is the running (possibly retained) one:
  /// the only case where closing it is meaningful.
  final bool canClose;

  final OptionsRow selected;

  /// The details panel replaces the row list; B returns to it.
  final bool detailsVisible;

  List<OptionsRow> get rows => [
    OptionsRow.details,
    OptionsRow.remove,
    if (canClose) OptionsRow.close,
  ];

  OptionsMenuState copyWith({OptionsRow? selected, bool? detailsVisible}) =>
      OptionsMenuState(
        node: node,
        canClose: canClose,
        selected: selected ?? this.selected,
        detailsVisible: detailsVisible ?? this.detailsVisible,
      );
}
