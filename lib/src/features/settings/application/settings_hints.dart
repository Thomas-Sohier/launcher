// The button hints at the foot of the Settings page, as values: most cursor
// moves leave them as they are, and the bar is only rebuilt when they change.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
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
  ),
);

ValueList<SettingsHint> settingsHints(
  SettingsNavState nav,
  SettingsStructure structure,
  Settings settings,
  AppStrings strings,
) {
  if (nav.editing) {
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
  final action = _actionLabel(nav, structure, settings);
  final clear = _clearLabel(nav, structure);
  final rowOption = nav.onContent ? nav.row?.option : null;
  // Its A already opens the help.
  final option = rowOption?.isMissing(structure.missingEnhancements) ?? false
      ? null
      : rowOption;
  return ValueList([
    if (action != null) (button: 'A', label: strings.text(action)),
    if (clear != null) (button: 'Y', label: strings.text(clear)),
    if (option != null) ...[
      (button: 'Y', label: strings.text('Help')),
      (
        button: 'X',
        label: strings.text(
          settings.quickPins.contains(option.key)
              ? 'Remove from the quick menu'
              : 'Add to the quick menu',
        ),
      ),
    ],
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
  if (!nav.onContent) {
    return category.listsApplications ||
            category
                .selectableRowIndexesFor(
                  settings,
                  screenBlanking: structure.screenBlanking,
                  chargeLimit: structure.chargeLimit,
                  hasBattery: structure.hasBattery,
                  canLearnGuide: structure.canLearnGuide,
                  ledControl: structure.ledControl,
                  rumbleControl: structure.rumbleControl,
                  missing: structure.missingEnhancements,
                )
                .isNotEmpty
        ? 'Select'
        : null;
  }
  switch (nav.subPage) {
    case ApplicationSubPage():
      return switch (kApplicationRows[nav.rowIndex].kind) {
        ApplicationRowKind.text => 'Edit',
        ApplicationRowKind.browse => 'Choose',
        ApplicationRowKind.choice => 'Adjust',
        ApplicationRowKind.toggle => 'Change',
        ApplicationRowKind.remove => 'Remove',
      };
    case GameFoldersSubPage():
      return nav.rowIndex == 0 ? 'Add' : 'Remove';
    case GameConfigSubPage():
      return null;
    case SubMenuSubPage():
      break;
    case null:
      if (category.listsApplications) {
        return nav.rowIndex == 0 ? 'Add' : 'Open';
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
  if (entry == null || !nav.onContent) return null;
  final row = kApplicationRows[nav.rowIndex];
  if (row.canClear?.call(entry) != true) return null;
  return row.field == ApplicationField.image ? 'No image' : 'Clear';
}
