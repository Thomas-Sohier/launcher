import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

final helpBubbleProvider = modalSliceProvider<HelpBubbleState>();

/// Read-only: A or B closes it.
class HelpBubble extends ConsumerWidget {
  const HelpBubble({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final help = ref.watch(helpBubbleProvider);
    if (help == null) return const SizedBox.shrink();
    return HelpBubblePanel(help: help);
  }
}

/// Reusable read-only help bubble panel for Settings and Quick Menu.
class HelpBubblePanel extends StatelessWidget {
  const HelpBubblePanel({super.key, required this.help});

  final HelpBubbleState help;

  @override
  Widget build(BuildContext context) {
    return ModalScope(
      builder: (context) {
        final strings = context.launcher.strings;
        final style = context.style;
        final note = help.note;
        return ModalPanel(
          panelKey: const ValueKey('help-bubble'),
          header: ModalHeader(
            icon: LucideIcons.circleQuestionMark,
            title: strings.text(help.title),
          ),
          body: [
            // A large interface on a small screen: the text scrolls rather
            // than push the hints out.
            Flexible(
              child: SingleChildScrollView(
                padding: style.modal.messagePadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, text) in help.paragraphs.indexed) ...[
                      if (i > 0) SizedBox(height: style.modal.itemInset),
                      Text(strings.text(text), style: style.text.bodyMuted),
                    ],
                    if (note != null) ...[
                      SizedBox(height: style.modal.itemInset),
                      Text(
                        strings.text(note),
                        style: style.text.bodyMuted.copyWith(
                          color: style.colors.accent,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          hints: [ControllerHint(button: 'B', label: strings.text('Close'))],
        );
      },
    );
  }
}
