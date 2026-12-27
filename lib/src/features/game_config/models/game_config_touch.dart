// What a tap means on the game configuration page. The page only names the
// row or the button; `GameConfigInput` does what the pad would.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';

@immutable
sealed class GameConfigTouch {
  const GameConfigTouch();
}

/// A scope pill; null is the global profile.
final class TouchScope extends GameConfigTouch {
  const TouchScope(this.game);
  final CatalogApplication? game;
}

final class TouchFullScreen extends GameConfigTouch {
  const TouchFullScreen();
}

/// A tab, or an entry of the sidebar.
final class TouchCategory extends GameConfigTouch {
  const TouchCategory(this.index);
  final int index;
}

/// Something on the row [id] (`GameConfigItem.id`).
sealed class TouchRowPart extends GameConfigTouch {
  const TouchRowPart(this.id);
  final String id;
}

/// The row itself: selected, and switched when it is a toggle.
final class TouchRow extends TouchRowPart {
  const TouchRow(super.id);
}

/// An arrow of a stepper.
final class TouchStep extends TouchRowPart {
  const TouchStep(super.id, this.delta);
  final int delta;
}

/// A segment, or a place on a slider.
final class TouchValue extends TouchRowPart {
  const TouchValue(super.id, this.value);
  final Object? value;
}

/// "Restore".
final class TouchReset extends TouchRowPart {
  const TouchReset(super.id);
}

/// "Pin".
final class TouchPin extends TouchRowPart {
  const TouchPin(super.id);
}
