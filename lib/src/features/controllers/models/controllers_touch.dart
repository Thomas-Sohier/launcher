import 'package:flutter/foundation.dart';
import 'package:launcher_input/launcher_input.dart' show NavKey;

/// A tap on the Controllers page: the entry [index] takes the cursor, then
/// [key] is pressed on it; null only selects.
@immutable
class ControllersTouch {
  const ControllersTouch(this.index, this.key);

  final int index;
  final NavKey? key;

  @override
  bool operator ==(Object other) =>
      other is ControllersTouch && index == other.index && key == other.key;

  @override
  int get hashCode => Object.hash(index, key);
}
