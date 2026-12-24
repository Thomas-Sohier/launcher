import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/settings/models/settings_schema.dart';

/// A page opened from a category, shown in the content pane in its place.
@immutable
sealed class SettingsSubPage {
  const SettingsSubPage(this.returnRow);

  /// Row of the category the cursor goes back to.
  final int returnRow;
}

/// The whole configuration of the added application [id].
final class ApplicationSubPage extends SettingsSubPage {
  const ApplicationSubPage(this.id, super.returnRow);

  final String id;

  @override
  bool operator ==(Object other) =>
      other is ApplicationSubPage &&
      id == other.id &&
      returnRow == other.returnRow;

  @override
  int get hashCode => Object.hash(id, returnRow);
}

/// Library › Game folders: "Add a folder…", then the folders.
final class GameFoldersSubPage extends SettingsSubPage {
  const GameFoldersSubPage(super.returnRow);

  @override
  bool operator ==(Object other) =>
      other is GameFoldersSubPage && returnRow == other.returnRow;

  @override
  int get hashCode => returnRow;
}

/// A declarative nested menu opened from a row with [RowDef.subRows].
final class SubMenuSubPage extends SettingsSubPage {
  const SubMenuSubPage(super.returnRow);

  @override
  bool operator ==(Object other) =>
      other is SubMenuSubPage && returnRow == other.returnRow;

  @override
  int get hashCode => returnRow;
}

/// Library › Game configuration (global defaults) shown inline as a Settings
/// sub-page while keeping the sidebar and header visible.
final class GameConfigSubPage extends SettingsSubPage {
  const GameConfigSubPage(super.returnRow);

  @override
  bool operator ==(Object other) =>
      other is GameConfigSubPage && returnRow == other.returnRow;

  @override
  int get hashCode => returnRow;
}

@immutable
class SettingsNavState {
  const SettingsNavState({
    this.categoryIndex = 0,
    this.rowIndex = 0,
    this.onContent = false,
    this.learning = false,
    this.editValue,
    this.subPage,
  });

  final int categoryIndex;

  /// Row under the cursor in what the content pane shows: the category, or
  /// [subPage] when one is open.
  final int rowIndex;
  final bool onContent;
  final bool learning;

  /// Editor position of the value being set, not saved yet; null when no row
  /// holds the focus.
  final int? editValue;

  /// Null on the category itself.
  final SettingsSubPage? subPage;

  bool get editing => editValue != null;

  CatDef get category => kSettingsSchema[categoryIndex];

  /// The schema row under the cursor; null on a custom sub-page or a list.
  RowDef? get row => switch (subPage) {
    null => category.rows.elementAtOrNull(rowIndex),
    SubMenuSubPage(:final returnRow) =>
      category.rows
          .elementAtOrNull(returnRow)
          ?.subRows
          .elementAtOrNull(rowIndex),
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is SettingsNavState &&
      categoryIndex == other.categoryIndex &&
      rowIndex == other.rowIndex &&
      onContent == other.onContent &&
      learning == other.learning &&
      editValue == other.editValue &&
      subPage == other.subPage;

  @override
  int get hashCode => Object.hash(
    categoryIndex,
    rowIndex,
    onContent,
    learning,
    editValue,
    subPage,
  );

  SettingsNavState copyWith({
    int? categoryIndex,
    int? rowIndex,
    bool? onContent,
    bool? learning,
    int? editValue,
    bool clearEditValue = false,
    SettingsSubPage? subPage,
    bool clearSubPage = false,
  }) {
    return SettingsNavState(
      categoryIndex: categoryIndex ?? this.categoryIndex,
      rowIndex: rowIndex ?? this.rowIndex,
      onContent: onContent ?? this.onContent,
      learning: learning ?? this.learning,
      editValue: clearEditValue ? null : editValue ?? this.editValue,
      subPage: clearSubPage ? null : subPage ?? this.subPage,
    );
  }
}
