// The button hints at the foot of the Settings page, as values: most cursor
// moves leave them as they are, and the bar is only rebuilt when they change.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/installed_applications.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';

/// A button and what it does here, already translated.
typedef SettingsHint = ({String button, String label});

final settingsHintsProvider = Provider.autoDispose<ValueList<SettingsHint>>(
  (ref) => settingsHints(
    ref.watch(settingsNavProvider),
    ref.watch(settingsViewProvider.select((v) => v.structure)),
    ref.watch(settingsProvider),
    ref.watch(stringsProvider),
    connection: switch (ref.watch(settingsNavProvider)) {
      SettingsNavState(
        subPage: ConnectionsSubPage(:final list),
        :final rowIndex?,
      ) =>
        ref.watch(connectionEntriesProvider(list)).elementAtOrNull(rowIndex),
      _ => null,
    },
    wifiPage: switch (ref.watch(settingsNavProvider)) {
      SettingsNavState(subPage: WifiNetworkSubPage(:final ssid)) => ref.watch(
        wifiPageProvider(ssid),
      ),
      _ => null,
    },
    installed: switch (ref.watch(settingsNavProvider)) {
      SettingsNavState(subPage: AddApplicationSubPage(), :final rowIndex?) =>
        ref
            .watch(installedApplicationsProvider)
            .value
            ?.elementAtOrNull(rowIndex),
      _ => null,
    },
  ),
);

/// The hints under the cursor; [connection] is the row of a connection list,
/// [wifiPage] the network whose page is open, [installed] the application of
/// the list one is added from (null on "Choose a file…").
ValueList<SettingsHint> settingsHints(
  SettingsNavState nav,
  SettingsStructure structure,
  Settings settings,
  AppStrings strings, {
  ConnectionEntry? connection,
  WifiPage? wifiPage,
  InstalledApplication? installed,
}) {
  if (nav.subPage is AddApplicationSubPage) {
    return ValueList([
      if (installed == null)
        (button: 'A', label: strings.text('Choose'))
      else if (installed.status == InstalledStatus.available)
        (button: 'A', label: strings.text('Add')),
      if (installed != null)
        (button: 'Y', label: strings.text('Choose a file…')),
      (button: 'B', label: strings.text('Back')),
    ]);
  }
  if (nav.subPage is WifiNetworkSubPage) {
    final item = wifiPage?.items.elementAtOrNull(nav.rowIndex ?? 0);
    final action = wifiPage?.actionLabel(item);
    return ValueList([
      if (action != null) (button: 'A', label: strings.text(action)),
      if (wifiPage?.help(item) != null)
        (button: '+', label: strings.text('Help')),
      (button: 'B', label: strings.text('Back')),
    ]);
  }
  if (nav.subPage is ConnectionsSubPage) {
    return _connectionHints(connection, strings);
  }
  if (nav.subPage is LogViewerSubPage) {
    return ValueList([
      (button: 'L / R', label: strings.text('Level')),
      (button: ControllerButtonGlyph.leftRight, label: strings.text('Domain')),
      (button: 'Y', label: strings.text('Refresh')),
      (button: 'B', label: strings.text('Back')),
    ]);
  }
  if (nav.subPage is HealthSubPage) {
    return ValueList([
      (button: 'Y', label: strings.text('Refresh')),
      (button: 'B', label: strings.text('Back')),
    ]);
  }
  if (nav.subPage is ActivityStatsSubPage) {
    return ValueList([(button: 'B', label: strings.text('Back'))]);
  }
  return switch (nav.activity) {
    EditingValue() => _editingHints(nav, settings, strings),
    // The learning card covers the page and words its own hint.
    Browsing() ||
    LearningButton() => _browsingHints(nav, structure, settings, strings),
  };
}

ValueList<SettingsHint> _connectionHints(
  ConnectionEntry? entry,
  AppStrings strings,
) {
  final action = entry == null ? null : connectionActionLabel(entry);
  return ValueList([
    if (action != null) (button: 'A', label: strings.text(action)),
    if (entry case WifiEntry(hasPage: true, opensPage: false))
      (button: 'X', label: strings.text('Details')),
    if (entry?.canForget ?? false) (button: 'Y', label: strings.text('Forget')),
    (button: 'B', label: strings.text('Back')),
  ]);
}

ValueList<SettingsHint> _editingHints(
  SettingsNavState nav,
  Settings settings,
  AppStrings strings,
) {
  // Only numbers have a large step, and only settings have numbers.
  final editor = nav.row?.editor;
  final large = editor == null || editor.largeStep == 0
      ? null
      : editor.label(settings, editor.largeStep, strings);
  return ValueList([
    (button: ControllerButtonGlyph.leftRight, label: strings.text('Adjust')),
    if (large != null) ...[
      (button: 'L', label: '−$large'),
      (button: 'R', label: '+$large'),
    ],
    (button: 'A', label: 'OK'),
    (button: 'B', label: strings.text('Cancel')),
  ]);
}

ValueList<SettingsHint> _browsingHints(
  SettingsNavState nav,
  SettingsStructure structure,
  Settings settings,
  AppStrings strings,
) {
  final action = _actionLabel(nav, structure, settings);
  final clear = _clearLabel(nav, structure);
  return ValueList([
    if (action != null) (button: 'A', label: strings.text(action)),
    if (clear != null) (button: 'Y', label: strings.text(clear)),
    (button: 'B', label: strings.text(nav.onContent ? 'Back' : 'Close')),
  ]);
}

/// Label of the A hint for the focused row; null hides it.
String? _actionLabel(
  SettingsNavState nav,
  SettingsStructure structure,
  Settings settings,
) {
  final category = nav.category;
  final rowIndex = nav.rowIndex;
  if (rowIndex == null) {
    return category.listsApplications ||
            category
                .selectableRowIndexesFor(settings, structure.capabilities)
                .isNotEmpty
        ? 'Select'
        : null;
  }
  switch (nav.subPage) {
    case ApplicationSubPage():
      return switch (kApplicationRows[rowIndex].kind) {
        ApplicationRowKind.text => 'Edit',
        ApplicationRowKind.browse => 'Choose',
        ApplicationRowKind.choice => 'Adjust',
        ApplicationRowKind.toggle => 'Change',
        ApplicationRowKind.remove => 'Remove',
      };
    case GameFoldersSubPage():
      return rowIndex == 0 ? 'Add' : 'Remove';
    case AddApplicationSubPage():
    case GameConfigSubPage():
    case ConnectionsSubPage():
    case WifiNetworkSubPage():
    case ActivityStatsSubPage():
    case LogViewerSubPage():
    case HealthSubPage():
      return null;
    case SubMenuSubPage():
      break;
    case null:
      if (category.listsApplications) {
        return rowIndex == 0 ? 'Add' : 'Open';
      }
  }
  final row = nav.row;
  if (row == null || !row.isSelectable) return null;
  if (row.navigates || row.isSubMenu) return 'Open';
  if (row.isCommand) return 'Run';
  if (row.opensKeyboard) return 'Edit';
  if (row.editor != null) return 'Adjust';
  return 'Change';
}

/// Label of the Y hint: what it empties on the focused row.
String? _clearLabel(SettingsNavState nav, SettingsStructure structure) {
  final entry = switch (nav.subPage) {
    ApplicationSubPage(:final id) =>
      structure.applications.where((e) => e.id == id).firstOrNull,
    _ => null,
  };
  final rowIndex = nav.rowIndex;
  if (entry == null || rowIndex == null) return null;
  final row = kApplicationRows[rowIndex];
  if (row.canClear?.call(entry) != true) return null;
  return row.field == ApplicationField.image ? 'No image' : 'Clear';
}
