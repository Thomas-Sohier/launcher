// The rows of an application's sub-page: the same rows as the rest of
// Settings, on a [MenuEntry] instead of the settings.

import 'package:flutter/widgets.dart' show IconData;
import 'package:launcher_ui/launcher_ui.dart' show LucideIcons;
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/settings/models/arguments_text.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/editing/row_editor.dart';

/// The rows of the sub-page, in order.
enum ApplicationField {
  launch,
  image,
  favorite,
  hidden,
  fullscreen,
  guideButton,
  pause,
  performance,
  remove,
  name,
  subtitle,
  badge,
  file,
  command,
  arguments,
  workingFolder,
}

/// What A does on a row.
enum ApplicationRowKind {
  /// Launches the application immediately (useful when hidden from home).
  launch,

  /// Asks for a text with the virtual keyboard.
  text,

  /// Opens the file browser.
  browse,

  /// Opens the cover & metadata actions modal (online search, local file, reset).
  coverMenu,

  /// Holds the focus; ←/→ walk the values (the common edit gesture).
  choice,

  /// Flips an on/off setting at once.
  toggle,

  /// Opens the performance and controller profile of the application.
  profile,

  /// Removes the application, after a confirmation.
  remove,
}

class ApplicationRowDef {
  const ApplicationRowDef(
    this.field,
    this.kind,
    this.label, {
    this.section,
    this.description,
    this.describe,
    this.icon,
    this.nameOf,
    this.on,
    this.editor,
    this.value,
    this.canClear,
    this.unavailable,
  });

  final ApplicationField field;
  final ApplicationRowKind kind;
  final String label;

  /// Heading shown above this row, opening a group.
  final String? section;

  /// Short help shown under the label (an AppStrings key); [describe] when it
  /// depends on the application.
  final String? description;
  final String Function(MenuEntry entry)? describe;

  final IconData? icon;

  /// Label holding the name of the application, instead of [label].
  final String Function(MenuEntry entry, AppStrings strings)? nameOf;

  /// State of the switch of a [ApplicationRowKind.toggle] row.
  final bool Function(MenuEntry entry, Settings settings)? on;
  final RowEditor<MenuEntry>? editor;

  /// The value at rest, for the rows without an [editor] or a switch.
  final String Function(MenuEntry entry, AppStrings strings)? value;

  /// Y empties the value while this holds.
  final bool Function(MenuEntry entry)? canClear;

  /// Why the row has no effect (AppStrings key), null when it has: dimmed with
  /// the reason, and skipped by the cursor.
  final String? Function(MenuEntry entry, Settings settings)? unavailable;

  bool isEnabled(MenuEntry entry, Settings settings) =>
      unavailable?.call(entry, settings) == null;

  String labelFor(MenuEntry entry, AppStrings strings) =>
      nameOf?.call(entry, strings) ?? strings.text(label);

  String? descriptionFor(MenuEntry entry, AppStrings strings) =>
      switch (describe?.call(entry) ?? description) {
        final text? => strings.text(text),
        null => null,
      };
}

/// Guide actions that behave alike share one choice: `open_menu` is
/// `pause_menu`, `disconnect` is `close`.
GuideAction guideChoice(GuideAction action) => switch (action) {
  GuideAction.openMenu => GuideAction.pauseMenu,
  GuideAction.disconnect => GuideAction.close,
  _ => action,
};

final _guideEditor = ChoiceEditor<MenuEntry, GuideAction>(
  options: const [
    GuideAction.pauseMenu,
    GuideAction.background,
    GuideAction.close,
  ],
  isCurrent: (entry, action) => guideChoice(entry.guideAction) == action,
  apply: (entry, action) => entry.copyWith(guideAction: action),
  optionLabel: (action, strings) => strings.text(switch (action) {
    GuideAction.background => 'Back to home',
    GuideAction.close || GuideAction.disconnect => 'Close the app',
    _ => 'Pause menu',
  }),
);

final _pauseEditor = ChoiceEditor<MenuEntry, AppProfile>(
  options: AppProfile.values,
  isCurrent: (entry, profile) => entry.profile == profile,
  apply: (entry, profile) => entry.copyWith(profile: profile),
  optionLabel: (profile, strings) => strings.text(switch (profile) {
    AppProfile.pausable => 'Yes',
    AppProfile.realtime => 'No, stays on screen',
    AppProfile.background => 'No, keeps playing',
  }),
);

/// The file an entry starts: the `.exe` handed to a runner, else the program.
String applicationFile(MenuEntry entry) =>
    findWindowsExecutableArg(entry.args) ?? entry.exec;

/// The command and its arguments on one line.
String commandLine(MenuEntry entry) =>
    joinArguments([entry.exec, ...entry.args]);

String _orNone(String? value, AppStrings strings) =>
    value == null || value.isEmpty ? strings.text('None') : value;

bool _hidden(MenuEntry entry, Settings settings) =>
    settings.home.hiddenEntryIds.contains(manualCatalogId(entry.id));

final List<ApplicationRowDef> kApplicationRows = List.unmodifiable([
  const ApplicationRowDef(
    ApplicationField.launch,
    ApplicationRowKind.launch,
    'Launch',
    section: 'Presentation',
    icon: LucideIcons.play,
    description: 'Start the application now (even if hidden from home)',
  ),
  ApplicationRowDef(
    ApplicationField.image,
    ApplicationRowKind.coverMenu,
    'Game info',
    icon: LucideIcons.info,
    describe: (e) => e.icon == null
        ? 'Search online (Steam / SteamGridDB) or choose a local image'
        : 'Custom cover active · search online, replace or reset',
    canClear: (e) => e.icon != null,
  ),
  ApplicationRowDef(
    ApplicationField.favorite,
    ApplicationRowKind.toggle,
    'Pin as a favourite on the home screen',
    description: 'Shows the application in the favourites row',
    on: (e, s) => s.home.favoriteEntries.contains(manualCatalogId(e.id)),
    // Hiding a tile also takes it out of the favourites.
    unavailable: (e, s) => _hidden(e, s) ? 'Hidden from the home screen' : null,
  ),
  const ApplicationRowDef(
    ApplicationField.hidden,
    ApplicationRowKind.toggle,
    'Hide from the home screen',
    description: 'Keeps the application here, without its tile',
    on: _hidden,
  ),
  ApplicationRowDef(
    ApplicationField.fullscreen,
    ApplicationRowKind.toggle,
    'Launch in full screen',
    section: 'Launch and session',
    description: 'Sway only: the game session is always full screen',
    on: (e, s) => e.fullscreen,
  ),
  ApplicationRowDef(
    ApplicationField.guideButton,
    ApplicationRowKind.choice,
    'Guide button action',
    description: 'What a short press does during the session',
    editor: _guideEditor,
  ),
  ApplicationRowDef(
    ApplicationField.pause,
    ApplicationRowKind.choice,
    'Pause in the background',
    description: 'Suspends the process under the Guide menu and on the home',
    editor: _pauseEditor,
    unavailable: (e, s) => guideChoice(e.guideAction) == GuideAction.pauseMenu
        ? null
        : 'Only when the Guide button opens the pause menu',
  ),
  ApplicationRowDef(
    ApplicationField.performance,
    ApplicationRowKind.profile,
    'Performance profile',
    section: 'Profile and management',
    icon: LucideIcons.gauge,
    nameOf: (e, strings) => strings.performanceProfileOf(e.title),
    description:
        'TDP, frame rate limit, OptiScaler, MAKO and controller for this title',
  ),
  const ApplicationRowDef(
    ApplicationField.remove,
    ApplicationRowKind.remove,
    'Remove from the list of applications',
    icon: LucideIcons.trash2,
    description: 'Removes the tile without uninstalling the program',
  ),
  ApplicationRowDef(
    ApplicationField.name,
    ApplicationRowKind.text,
    'Name',
    section: 'Advanced',
    value: (e, strings) => e.title,
  ),
  ApplicationRowDef(
    ApplicationField.subtitle,
    ApplicationRowKind.text,
    'Subtitle',
    description: 'Second line under the name of the tile',
    value: (e, strings) => _orNone(e.subtitle, strings),
  ),
  ApplicationRowDef(
    ApplicationField.badge,
    ApplicationRowKind.text,
    'Badge',
    description: 'A few letters shown on the tile',
    value: (e, strings) => _orNone(e.badge, strings),
  ),
  ApplicationRowDef(
    ApplicationField.file,
    ApplicationRowKind.browse,
    'File',
    description: 'Another file also replaces the name, command and folder',
    value: (e, strings) => p.basename(applicationFile(e)),
  ),
  ApplicationRowDef(
    ApplicationField.command,
    ApplicationRowKind.text,
    'Launch command',
    description: 'The program that is started',
    value: (e, strings) => e.exec,
  ),
  ApplicationRowDef(
    ApplicationField.arguments,
    ApplicationRowKind.text,
    'Arguments',
    description: 'Separated by spaces; "quotes" keep spaces in one',
    value: (e, strings) => _orNone(joinArguments(e.args), strings),
  ),
  ApplicationRowDef(
    ApplicationField.workingFolder,
    ApplicationRowKind.browse,
    'Working folder',
    description: 'Folder the program is started from',
    value: (e, strings) => _orNone(e.cwd, strings),
    canClear: (e) => e.cwd != null,
  ),
]);

/// Rows of a [CatalogApplicationSubPage] (auto-detected Steam, Flatpak,
/// emulation, or local game folder title).
enum CatalogAppField { launch, cover, favorite, hidden, performance }
