import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_search_state.dart';
import 'package:switch_launcher/src/features/settings/models/connection_entry.dart';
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

/// Cover, provider mapping, visibility and profile of an auto-detected
/// catalogue application [catalogId] (Steam, Flatpak, emulation, game folders).
final class CatalogApplicationSubPage extends SettingsSubPage {
  const CatalogApplicationSubPage(this.catalogId, super.returnRow);

  final String catalogId;

  @override
  bool operator ==(Object other) =>
      other is CatalogApplicationSubPage &&
      catalogId == other.catalogId &&
      returnRow == other.returnRow;

  @override
  int get hashCode => Object.hash(catalogId, returnRow);
}

/// Applications › <Application> › Artwork: Cover & Background image.
final class ArtworkSubPage extends SettingsSubPage {
  const ArtworkSubPage({
    required this.target,
    required this.canBrowseLocal,
    required this.parent,
    required int returnRow,
  }) : super(returnRow);

  final ArtworkSearchTarget target;
  final bool canBrowseLocal;
  final SettingsSubPage parent;

  @override
  bool operator ==(Object other) =>
      other is ArtworkSubPage &&
      target == other.target &&
      canBrowseLocal == other.canBrowseLocal &&
      parent == other.parent &&
      returnRow == other.returnRow;

  @override
  int get hashCode => Object.hash(target, canBrowseLocal, parent, returnRow);
}

/// Applications › Add an application: the installed applications, then
/// "Choose a file…".
final class AddApplicationSubPage extends SettingsSubPage {
  const AddApplicationSubPage(super.returnRow);

  @override
  bool operator ==(Object other) =>
      other is AddApplicationSubPage && returnRow == other.returnRow;

  @override
  int get hashCode => returnRow;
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

/// Library › Game configuration (global defaults), or the profile of an added
/// application, shown inline as a Settings sub-page while keeping the sidebar
/// and header visible.
final class GameConfigSubPage extends SettingsSubPage {
  const GameConfigSubPage(super.returnRow, {this.from});

  /// The application page it was opened from, where B goes back; null when
  /// that is the category.
  final ApplicationSubPage? from;

  @override
  bool operator ==(Object other) =>
      other is GameConfigSubPage &&
      returnRow == other.returnRow &&
      from == other.from;

  @override
  int get hashCode => Object.hash(returnRow, from);
}

/// Connections › Wi-Fi networks, Bluetooth devices or WireGuard.
final class ConnectionsSubPage extends SettingsSubPage {
  const ConnectionsSubPage(this.list, super.returnRow);

  final ConnectionList list;

  @override
  bool operator ==(Object other) =>
      other is ConnectionsSubPage &&
      list == other.list &&
      returnRow == other.returnRow;

  @override
  int get hashCode => Object.hash(list, returnRow);
}

/// The saved network [ssid], opened from the list of networks or from the
/// Connections page itself.
final class WifiNetworkSubPage extends SettingsSubPage {
  WifiNetworkSubPage(this.ssid, ConnectionsSubPage this.list)
    : super(list.returnRow);

  const WifiNetworkSubPage.fromHub(this.ssid, super.returnRow) : list = null;

  final String ssid;

  /// The list it was opened from, where B goes back; null for the Connections
  /// page.
  final ConnectionsSubPage? list;

  @override
  bool operator ==(Object other) =>
      other is WifiNetworkSubPage &&
      ssid == other.ssid &&
      list == other.list &&
      returnRow == other.returnRow;

  @override
  int get hashCode => Object.hash(ssid, list, returnRow);
}

/// Profile › Activity statistics (total play time, top games, recent launches).
final class ActivityStatsSubPage extends SettingsSubPage {
  const ActivityStatsSubPage(super.returnRow);

  @override
  bool operator ==(Object other) =>
      other is ActivityStatsSubPage && returnRow == other.returnRow;

  @override
  int get hashCode => returnRow;
}

/// System › Logs (controller-navigable launcher.log viewer).
final class LogViewerSubPage extends SettingsSubPage {
  const LogViewerSubPage(super.returnRow);

  @override
  bool operator ==(Object other) =>
      other is LogViewerSubPage && returnRow == other.returnRow;

  @override
  int get hashCode => returnRow;
}

/// System › System health (asynchronous backend health checks).
final class HealthSubPage extends SettingsSubPage {
  const HealthSubPage(super.returnRow);

  @override
  bool operator ==(Object other) =>
      other is HealthSubPage && returnRow == other.returnRow;

  @override
  int get hashCode => returnRow;
}

/// What the selected row is busy with. Anything but [Browsing] holds the
/// cursor where it is.
@immutable
sealed class SettingsActivity {
  const SettingsActivity();
}

final class Browsing extends SettingsActivity {
  const Browsing();

  @override
  bool operator ==(Object other) => other is Browsing;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// Waiting for the gesture that becomes the Guide button.
final class LearningButton extends SettingsActivity {
  const LearningButton();

  @override
  bool operator ==(Object other) => other is LearningButton;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// Setting a value, not saved yet.
final class EditingValue extends SettingsActivity {
  const EditingValue(this.value);

  /// Position in the editor of the row.
  final int value;

  @override
  bool operator ==(Object other) =>
      other is EditingValue && value == other.value;

  @override
  int get hashCode => value;
}

/// Where the cursor is. Only the content pane has rows, hence sub-pages and
/// activities.
@immutable
sealed class SettingsCursor {
  const SettingsCursor();
}

final class SidebarCursor extends SettingsCursor {
  const SidebarCursor();

  @override
  bool operator ==(Object other) => other is SidebarCursor;

  @override
  int get hashCode => runtimeType.hashCode;
}

final class ContentCursor extends SettingsCursor {
  const ContentCursor(
    this.rowIndex, {
    this.subPage,
    this.activity = const Browsing(),
  });

  /// Row in what the content pane shows: the category, or [subPage].
  final int rowIndex;

  /// Null on the category itself.
  final SettingsSubPage? subPage;
  final SettingsActivity activity;

  @override
  bool operator ==(Object other) =>
      other is ContentCursor &&
      rowIndex == other.rowIndex &&
      subPage == other.subPage &&
      activity == other.activity;

  @override
  int get hashCode => Object.hash(rowIndex, subPage, activity);
}

@immutable
class SettingsNavState {
  const SettingsNavState({
    this.categoryIndex = 0,
    this.cursor = const SidebarCursor(),
  });

  final int categoryIndex;
  final SettingsCursor cursor;

  bool get onContent => cursor is ContentCursor;

  /// Null in the sidebar.
  int? get rowIndex => switch (cursor) {
    SidebarCursor() => null,
    ContentCursor(:final rowIndex) => rowIndex,
  };

  SettingsSubPage? get subPage => switch (cursor) {
    SidebarCursor() => null,
    ContentCursor(:final subPage) => subPage,
  };

  SettingsActivity get activity => switch (cursor) {
    SidebarCursor() => const Browsing(),
    ContentCursor(:final activity) => activity,
  };

  /// Editor position of the value being set; null when none is.
  int? get editValue => switch (activity) {
    EditingValue(:final value) => value,
    Browsing() || LearningButton() => null,
  };

  CatDef get category => kSettingsSchema[categoryIndex];

  /// The schema row under the cursor; null in the sidebar, on a custom
  /// sub-page or on a list.
  RowDef? get row => switch (cursor) {
    SidebarCursor() => null,
    ContentCursor(:final rowIndex) when rowIndex < 0 => null,
    ContentCursor(:final rowIndex, :final subPage) => switch (subPage) {
      null => category.rows.elementAtOrNull(rowIndex),
      SubMenuSubPage(:final returnRow) when returnRow >= 0 =>
        category.rows
            .elementAtOrNull(returnRow)
            ?.subRows
            .elementAtOrNull(rowIndex),
      _ => null,
    },
  };

  /// The cursor on row [index] of the page it is on, or of the category when
  /// it comes from the sidebar.
  SettingsNavState onRow(int index) => SettingsNavState(
    categoryIndex: categoryIndex,
    cursor: ContentCursor(index, subPage: subPage),
  );

  /// The row under the cursor takes up [activity]; nothing in the sidebar.
  SettingsNavState doing(SettingsActivity activity) => switch (cursor) {
    SidebarCursor() => this,
    ContentCursor(:final rowIndex, :final subPage) => SettingsNavState(
      categoryIndex: categoryIndex,
      cursor: ContentCursor(rowIndex, subPage: subPage, activity: activity),
    ),
  };

  @override
  bool operator ==(Object other) =>
      other is SettingsNavState &&
      categoryIndex == other.categoryIndex &&
      cursor == other.cursor;

  @override
  int get hashCode => Object.hash(categoryIndex, cursor);
}
