// State of the "close the game?" confirmation of the Guide menu.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// Cancel comes first and is the default: a double press of A must not lose
/// unsaved progress.
enum CloseGameChoice { cancel, close }

@immutable
class CloseGameState implements LauncherModal {
  const CloseGameState([this.selected = CloseGameChoice.cancel]);

  final CloseGameChoice selected;

  CloseGameState moved(int delta) =>
      CloseGameState(cycleChoice(CloseGameChoice.values, selected, delta));

  @override
  bool operator ==(Object other) =>
      other is CloseGameState && other.selected == selected;

  @override
  int get hashCode => selected.hashCode;
}
