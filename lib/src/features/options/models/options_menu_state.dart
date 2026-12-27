// State of the tile Options menu (X on a home tile).
//
// Pure and synchronous: the state only holds the highlighted row and whether
// the read-only details panel replaced the list; it lives in the shared modal
// slot. The shell owns input routing,
// the settings layer owns persistence, the lifecycle owns closing the app.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// Rows of the Options menu, in display order.
enum OptionsRow {
  /// Starts the application, or resumes the one kept paused.
  play,

  /// Opens the unified Game Configuration page in Per-game mode.
  configure,

  /// Pins the application into the favourites, or unpins it; the menu stays.
  favorite,

  /// Read-only view: source, type, profile, command and identifier.
  details,

  /// Hides the tile from the home list (`hidden_entries` in the config).
  remove,

  /// Closes the application when it is the running one.
  close,
}

@immutable
class OptionsMenuState implements LauncherModal {
  const OptionsMenuState({
    required this.node,
    required this.canClose,
    this.selected = OptionsRow.play,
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
    OptionsRow.play,
    OptionsRow.configure,
    OptionsRow.favorite,
    OptionsRow.details,
    OptionsRow.remove,
    if (canClose) OptionsRow.close,
  ];

  /// Moves the highlight among the visible rows, wrapping at both ends like
  /// the other modal lists. The details panel has no selection.
  OptionsMenuState moved(int delta) {
    if (detailsVisible) return this;
    return copyWith(selected: cycleChoice(rows, selected, delta));
  }

  OptionsMenuState copyWith({OptionsRow? selected, bool? detailsVisible}) =>
      OptionsMenuState(
        node: node,
        canClose: canClose,
        selected: selected ?? this.selected,
        detailsVisible: detailsVisible ?? this.detailsVisible,
      );

  @override
  bool operator ==(Object other) =>
      other is OptionsMenuState &&
      other.node == node &&
      other.canClose == canClose &&
      other.selected == selected &&
      other.detailsVisible == detailsVisible;

  @override
  int get hashCode => Object.hash(node, canClose, selected, detailsVisible);
}
