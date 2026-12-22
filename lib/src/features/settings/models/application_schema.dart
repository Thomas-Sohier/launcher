// The rows of an application's sub-page: the same rows as the rest of
// Settings, on a [MenuEntry] instead of the settings.

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/editing/row_editor.dart';

import 'arguments_text.dart';

/// The rows of the sub-page, in order.
enum ApplicationField {
  name,
  subtitle,
  badge,
  image,
  file,
  command,
  arguments,
  workingFolder,
  windowType,
  fullscreen,
  guideButton,
  pause,
  remove,
}

/// What A does on a row.
enum ApplicationRowKind {
  /// Asks for a text with the virtual keyboard.
  text,

  /// Opens the file browser.
  browse,

  /// Holds the focus; ←/→ walk the values (the common edit gesture).
  choice,

  /// Flips an on/off setting at once.
  toggle,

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
    this.editor,
    this.value,
    this.canClear,
    this.enabledWhen,
  });

  final ApplicationField field;
  final ApplicationRowKind kind;
  final String label;

  /// Heading shown above this row, opening a group.
  final String? section;

  /// Short help shown under the label while the row is selected.
  final String? description;
  final RowEditor<MenuEntry>? editor;

  /// The value at rest, for the rows without an [editor] or a switch.
  final String Function(MenuEntry entry, AppStrings strings)? value;

  /// Y empties the value while this holds.
  final bool Function(MenuEntry entry)? canClear;

  /// The row has no effect otherwise: dimmed and skipped by the cursor.
  final bool Function(MenuEntry entry)? enabledWhen;

  bool isEnabled(MenuEntry entry) => enabledWhen?.call(entry) ?? true;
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
    GuideAction.background => 'Goes to the home screen',
    GuideAction.close || GuideAction.disconnect => 'Closes it',
    _ => 'Opens the Guide menu',
  }),
);

final _pauseEditor = ChoiceEditor<MenuEntry, AppProfile>(
  options: AppProfile.values,
  isCurrent: (entry, profile) => entry.profile == profile,
  apply: (entry, profile) => entry.copyWith(profile: profile),
  optionLabel: (profile, strings) => strings.text(switch (profile) {
    AppProfile.pausable => 'Pauses it',
    AppProfile.realtime => 'Keeps it on screen',
    AppProfile.background => 'Lets it play behind',
  }),
);

final _typeEditor = ChoiceEditor<MenuEntry, EntryType>(
  options: EntryType.values,
  isCurrent: (entry, type) => entry.type == type,
  apply: (entry, type) => entry.copyWith(type: type),
  optionLabel: (type, strings) =>
      strings.text(type == EntryType.x11 ? 'X11' : 'Native'),
);

/// The file an entry starts: the `.exe` handed to a runner, else the program.
String applicationFile(MenuEntry entry) {
  final first = entry.args.firstOrNull;
  return first != null && p.extension(first).toLowerCase() == '.exe'
      ? first
      : entry.exec;
}

/// The command and its arguments on one line.
String commandLine(MenuEntry entry) =>
    joinArguments([entry.exec, ...entry.args]);

String _orNone(String? value, AppStrings strings) =>
    value == null || value.isEmpty ? strings.text('None') : value;

final List<ApplicationRowDef> kApplicationRows = List.unmodifiable([
  ApplicationRowDef(
    ApplicationField.name,
    ApplicationRowKind.text,
    'Name',
    section: 'Identity',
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
    ApplicationField.image,
    ApplicationRowKind.browse,
    'Image',
    value: (e, strings) =>
        _orNone(e.icon == null ? null : p.basename(e.icon!), strings),
    canClear: (e) => e.icon != null,
  ),
  ApplicationRowDef(
    ApplicationField.file,
    ApplicationRowKind.browse,
    'File',
    section: 'Launch',
    description: 'Another file also replaces the name, command and folder',
    value: (e, strings) => p.basename(applicationFile(e)),
  ),
  ApplicationRowDef(
    ApplicationField.command,
    ApplicationRowKind.text,
    'Command',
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
  ApplicationRowDef(
    ApplicationField.windowType,
    ApplicationRowKind.choice,
    'Window type',
    description: 'Shown in the tile details; it does not change the launch',
    editor: _typeEditor,
  ),
  const ApplicationRowDef(
    ApplicationField.fullscreen,
    ApplicationRowKind.toggle,
    'Full screen',
    description: 'Sway only: the game session is always full screen',
  ),
  ApplicationRowDef(
    ApplicationField.guideButton,
    ApplicationRowKind.choice,
    'Guide button',
    section: 'Behaviour',
    description: 'What the Guide button does while this application runs',
    editor: _guideEditor,
  ),
  ApplicationRowDef(
    ApplicationField.pause,
    ApplicationRowKind.choice,
    'While the Guide menu is open',
    description:
        'Pause it (games), keep it shown (streaming) or let it play (music)',
    editor: _pauseEditor,
    enabledWhen: (e) => guideChoice(e.guideAction) == GuideAction.pauseMenu,
  ),
  const ApplicationRowDef(
    ApplicationField.remove,
    ApplicationRowKind.remove,
    'Remove this application',
    section: 'Removal',
    description: 'Its tile goes away; the file is not deleted',
  ),
]);
