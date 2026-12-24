// The virtual keyboard above the current page, while a text is being asked.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_scope_host.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class TextEntryLayer extends ConsumerWidget {
  const TextEntryLayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entry = ref.watch(textEntryProvider);
    return ModalPresence(child: entry == null ? null : _keyboard(entry));
  }

  Widget _keyboard(TextEntryState entry) {
    return LauncherScopeHost(
      // Mounted above the pages' Scaffold: gives the texts their defaults.
      child: Material(
        type: MaterialType.transparency,
        child: Builder(
          builder: (context) => VirtualKeyboard(
            title: entry.request.title,
            placeholder: entry.request.placeholder,
            model: entry.keyboard,
            canSubmit: entry.canSubmit,
            labels: _labels(context.launcher.strings),
          ),
        ),
      ),
    );
  }

  static KeyboardLabels _labels(AppStrings strings) => KeyboardLabels(
    type: strings.typeAction,
    cancel: strings.text('Cancel'),
    delete: strings.text('Delete'),
    space: strings.text('Space'),
    cursor: strings.text('Cursor'),
    symbols: strings.text('Symbols'),
    letters: strings.text('Letters'),
    ok: strings.text('OK'),
    shift: strings.text('Shift'),
    caretLeft: strings.text('Cursor left'),
    caretRight: strings.text('Cursor right'),
  );
}
