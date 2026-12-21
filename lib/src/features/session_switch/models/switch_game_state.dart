// State of the "switch game" list of the Guide menu.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

@immutable
class SwitchGameState implements LauncherModal {
  const SwitchGameState(this.candidates, [this.selected = 0]);

  /// Applications offered, most recently launched first; never empty.
  final List<CatalogApplication> candidates;

  final int selected;

  CatalogApplication get target => candidates[selected];

  /// Moves the highlight, wrapping at both ends.
  SwitchGameState moved(int delta) =>
      at((selected + delta) % candidates.length);

  SwitchGameState at(int index) => SwitchGameState(candidates, index);

  @override
  bool operator ==(Object other) =>
      other is SwitchGameState &&
      listEquals(other.candidates, candidates) &&
      other.selected == selected;

  @override
  int get hashCode => Object.hash(Object.hashAll(candidates), selected);
}
