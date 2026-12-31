// The button hints at the foot of the Settings page, as values: most cursor
// moves leave them as they are, and the bar is only rebuilt when they change.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/artwork_search/application/game_metadata_store.dart';
import 'package:switch_launcher/src/features/catalog/application/installed_applications.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_hints.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';

/// A button and what it does here, already translated.
typedef SettingsHint = ({String button, String label});

final settingsHintsProvider = Provider.autoDispose<ValueList<SettingsHint>>(
  // The file browser covers the page and words its own hints.
  (ref) {
    if (ref.watch(filePanelProvider.select((panel) => panel != null))) {
      return ValueList(const []);
    }
    final nav = ref.watch(settingsNavProvider);
    if (onGameConfig(nav)) return ref.watch(gameConfigHintsProvider);
    final settings = _needsSettings(nav)
        ? ref.watch(settingsProvider)
        : const Settings();
    return settingsHints(
      nav,
      ref.watch(settingsViewProvider.select((v) => v.structure)),
      settings,
      ref.watch(stringsProvider),
      connection: switch (nav) {
        SettingsNavState(
          subPage: ConnectionsSubPage(:final list),
          :final rowIndex?,
        ) =>
          ref.watch(connectionEntriesProvider(list)).elementAtOrNull(rowIndex),
        SettingsNavState(subPage: null, row: RowDef(:final slot?)) => ref.watch(
          connectionsHubProvider,
        )[slot],
        _ => null,
      },
      wifiPage: switch (nav) {
        SettingsNavState(subPage: WifiNetworkSubPage(:final ssid)) => ref.watch(
          wifiPageProvider(ssid),
        ),
        _ => null,
      },
      installed: switch (nav) {
        SettingsNavState(subPage: AddApplicationSubPage(), :final rowIndex?) =>
          ref
              .watch(installedApplicationsProvider)
              .value
              ?.elementAtOrNull(rowIndex),
        _ => null,
      },
      unavailable: switch (nav.row?.unavailable) {
        final reason? => ref.watch(
          settingsViewProvider.select((view) => reason(view) != null),
        ),
        null => false,
      },
      canClearArtwork: switch (nav) {
        SettingsNavState(
          subPage: ArtworkSubPage(:final target),
          :final rowIndex?,
        ) =>
          switch (rowIndex) {
            0 =>
              target.manualEntryId != null
                  ? ref.watch(
                      configProvider.select(
                        (c) =>
                            c.value?.entryById(target.manualEntryId!)?.icon !=
                            null,
                      ),
                    )
                  : ref.watch(
                      settingsProvider.select(
                        (s) => s.sources.customArtworks.containsKey(
                          target.catalogId,
                        ),
                      ),
                    ),
            1 => ref.watch(
              gameMetadataProvider.select(
                (m) => (m.value?[target.catalogId]?.heroPath ?? '').isNotEmpty,
              ),
            ),
            _ => false,
          },
        _ => false,
      },
    );
  },
);

bool _needsSettings(SettingsNavState nav) => switch (nav.subPage) {
  AddApplicationSubPage() ||
  ArtworkSubPage() ||
  WifiNetworkSubPage() ||
  ConnectionsSubPage() ||
  LogViewerSubPage() ||
  HealthSubPage() ||
  ActivityStatsSubPage() ||
  GameConfigSubPage() => false,
  _ when nav.row?.slot != null => false,
  _ => switch (nav.activity) {
    EditingValue() => (nav.row?.editor?.largeStep ?? 0) > 0,
    Browsing() || LearningButton() =>
      nav.rowIndex == null &&
          !nav.category.listsApplications &&
          !nav.category.embedsGameConfig,
  },
};

/// The game configuration has its own cursor, and its own hints.
bool onGameConfig(SettingsNavState nav) =>
    nav.subPage is GameConfigSubPage ||
    nav.onContent && nav.subPage == null && nav.category.embedsGameConfig;

/// The hints under the cursor; [connection] is the row of a connection list,
/// [wifiPage] the network whose page is open, [installed] the application of
/// the list one is added from (null on "Choose a file…"). A dimmed row
/// ([unavailable]) has no A.
ValueList<SettingsHint> settingsHints(
  SettingsNavState nav,
  SettingsStructure structure,
  Settings settings,
  AppStrings strings, {
  ConnectionEntry? connection,
  WifiPage? wifiPage,
  InstalledApplication? installed,
  bool unavailable = false,
  bool canClearArtwork = false,
}) {
  if (nav.subPage is ArtworkSubPage) {
    final action = nav.rowIndex == 2 ? 'Edit' : 'Choose';
    return ValueList([
      (button: 'A', label: strings.text(action)),
      if (canClearArtwork) (button: 'Y', label: strings.text('Clear')),
      (button: 'B', label: strings.text('Back')),
    ]);
  }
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
  if (nav.subPage is ConnectionsSubPage || nav.row?.slot != null) {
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
    Browsing() || LearningButton() => _browsingHints(
      nav,
      structure,
      settings,
      strings,
      unavailable: unavailable,
    ),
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
  final large = switch (nav.row) {
    RowDef(editor: final editor?) when editor.largeStep > 0 =>
      editor.largeStepLabel(settings, strings),
    // Every number of the machine is a percentage.
    RowDef(machineEditor: final editor?) when editor.largeStep > 0 =>
      percentLabel(editor.largeStep, strings),
    _ => null,
  };
  return ValueList([
    if (nav.row?.look == RowLook.swatches)
      (button: ControllerButtonGlyph.dpad, label: strings.text('Choose'))
    else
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
  AppStrings strings, {
  required bool unavailable,
}) {
  final action = unavailable ? null : _actionLabel(nav, structure, settings);
  final clear = _clearLabel(nav, structure);
  return ValueList([
    if (action != null) (button: 'A', label: strings.text(action)),
    if (nav.onContent &&
        nav.subPage == null &&
        nav.category.listsApplications) ...[
      (button: 'X', label: strings.text('Filter')),
      if ((nav.rowIndex ?? 0) > 0)
        (button: 'Y', label: strings.text('Profile')),
    ],
    if (clear != null) (button: 'Y', label: strings.text(clear)),
    if (nav.row?.help.isNotEmpty ?? false)
      (button: '+', label: strings.text('Help')),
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
            category.embedsGameConfig ||
            category
                .selectableRowIndexesFor(settings, structure.capabilities)
                .isNotEmpty
        ? 'Select'
        : null;
  }
  switch (nav.subPage) {
    case ApplicationSubPage():
      final row = kApplicationRows.elementAtOrNull(rowIndex);
      if (row == null) return null;
      return switch (row.kind) {
        ApplicationRowKind.launch => 'Launch',
        ApplicationRowKind.text => 'Edit',
        ApplicationRowKind.browse => 'Choose',
        ApplicationRowKind.coverMenu => 'Open',
        ApplicationRowKind.choice => 'Adjust',
        ApplicationRowKind.toggle => 'Change',
        ApplicationRowKind.profile => 'Open',
        ApplicationRowKind.remove => 'Remove',
      };
    case CatalogApplicationSubPage():
      final field = CatalogAppField.values.elementAtOrNull(rowIndex);
      if (field == null) return null;
      return switch (field) {
        CatalogAppField.launch => 'Launch',
        CatalogAppField.cover => 'Open',
        CatalogAppField.favorite || CatalogAppField.hidden => 'Change',
        CatalogAppField.performance => 'Open',
      };
    case GameFoldersSubPage():
      return rowIndex == 0 ? 'Add' : 'Remove';
    case ArtworkSubPage():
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
        return switch (rowIndex) {
          -1 => 'Run',
          0 => 'Add',
          _ => 'Open',
        };
      }
  }
  final row = nav.row;
  if (row == null || !row.isSelectable) return null;
  if (row.navigates || row.isSubMenu) return 'Open';
  if (row.isCommand) return 'Run';
  if (row.opensKeyboard) return 'Edit';
  if (row.look == RowLook.swatches) return 'Choose';
  if (row.isSwitch || row.action == SettingsRowAction.reassignGuide) {
    return 'Change';
  }
  return 'Adjust';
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
  final row = kApplicationRows.elementAtOrNull(rowIndex);
  if (row?.canClear?.call(entry) != true) return null;
  return row!.field == ApplicationField.image ? 'No image' : 'Clear';
}
