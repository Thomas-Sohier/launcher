import 'package:flutter/foundation.dart';
import 'package:launcher_input/launcher_input.dart';

/// A button drawn at the end of a row: the finger puts the cursor on [row] and
/// presses [key], so it does exactly what the controller does there.
@immutable
class SettingsRowTouch {
  const SettingsRowTouch(this.row, this.key);

  final int row;
  final NavKey key;

  @override
  bool operator ==(Object other) =>
      other is SettingsRowTouch && row == other.row && key == other.key;

  @override
  int get hashCode => Object.hash(row, key);
}

/// The bin at the end of a game folder: asks before forgetting it.
@immutable
class RemoveFolderTouch {
  const RemoveFolderTouch(this.folder);

  final String folder;

  @override
  bool operator ==(Object other) =>
      other is RemoveFolderTouch && folder == other.folder;

  @override
  int get hashCode => folder.hashCode;
}
