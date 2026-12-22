// The rows of Settings › Graphics, drawn from the enhancement catalogue: a
// system added there appears here without a line to write.

import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/settings/models/settings_schema.dart';
import 'package:switch_launcher/src/shared/editing/row_editor.dart';

/// Per system: its name, what it is for, then its options (left out while the
/// machine lacks the system; the first row says why).
List<RowDef> enhancementRows() => [
  for (final system in kEnhancements) ...[
    RowDef(system.name, isSectionHeading: true),
    RowDef(
      'What is it for?',
      system: system,
      value: (v, s, strings) => strings.text(
        (v.missingEnhancements[system.id] ?? EnhancementStatus.detected).label,
      ),
    ),
    for (final option in system.options)
      RowDef(
        option.label,
        system: system,
        option: option,
        value: (v, s, strings) =>
            strings.text(v.missingEnhancements[option.key]?.label ?? ''),
        description: option.description,
        enabledWhen: (s) => EnhancementValues(s.enhancements).applies(option),
        toggle: option.isToggle
            ? (v, s) => EnhancementValues(s.enhancements).isOn(option)
            : null,
        editor: option.isToggle ? null : _editor(option),
      ),
  ],
];

ChoiceEditor<Settings, EnhancementChoice> _editor(EnhancementOption option) =>
    ChoiceEditor(
      options: option.choices,
      isCurrent: (s, choice) =>
          EnhancementValues(s.enhancements)[option] == choice.id,
      apply: (s, choice) => s.withEnhancement(option.key, choice.id),
      optionLabel: (choice, strings) => strings.text(choice.label),
    );

/// What Y shows on [row]; null when it has no help.
HelpBubbleState? rowHelp(RowDef row, EnhancementGaps missing) {
  final system = row.system;
  if (system == null) return null;
  final option = row.option;
  if (option == null) {
    return HelpBubbleState(
      system.name,
      system.help,
      note: missing.containsKey(system.id) ? system.requirement : null,
    );
  }
  return HelpBubbleState(
    option.label,
    option.help,
    note: option.isMissing(missing)
        ? option.requirement
        : option.live
        ? 'Can be changed while playing.'
        : 'Applies the next time a game starts.',
  );
}
