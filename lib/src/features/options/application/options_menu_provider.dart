// UI state of the tile Options menu: `null` means "closed".

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';

final optionsMenuProvider =
    NotifierProvider<OptionsMenuNotifier, OptionsMenuState?>(
      OptionsMenuNotifier.new,
    );

class OptionsMenuNotifier extends Notifier<OptionsMenuState?> {
  @override
  OptionsMenuState? build() => null;

  void show(CatalogApplication node, {bool canClose = false}) =>
      state = OptionsMenuState(node: node, canClose: canClose);

  void hide() => state = null;

  /// Moves the highlight among the visible rows, wrapping at both ends like the
  /// other modal lists. The details panel has no selection.
  void move(int delta) {
    final current = state;
    if (current == null || current.detailsVisible) return;
    final rows = current.rows;
    final index =
        (rows.indexOf(current.selected) + delta + rows.length) % rows.length;
    state = current.copyWith(selected: rows[index]);
  }

  void showDetails() {
    final current = state;
    if (current == null) return;
    state = current.copyWith(detailsVisible: true);
  }

  /// Returns false when the menu is already showing its row list.
  bool back() {
    final current = state;
    if (current == null || !current.detailsVisible) return false;
    state = current.copyWith(detailsVisible: false);
    return true;
  }
}
