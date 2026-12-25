// Settings › System › Software update: the version and its release notes,
// scrolled with the d-pad, before A installs it.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/update/models/release_notes_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

final releaseNotesProvider = modalSliceProvider<ReleaseNotesState>();

class ReleaseNotesDialog extends ConsumerWidget {
  const ReleaseNotesDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(releaseNotesProvider.select((s) => s?.update));
    return ModalPresence(
      child: update == null
          ? null
          : ModalScope(
              builder: (context) {
                final strings = context.launcher.strings;
                return ModalPanel(
                  panelKey: const ValueKey('release-notes-dialog'),
                  header: ModalHeader(
                    icon: Icons.system_update_alt_rounded,
                    title: strings.updateNotesTitle(update.version),
                  ),
                  body: [
                    _Notes(
                      update.notes.trim().isEmpty
                          ? strings.text('No release notes.')
                          : update.notes.trim(),
                    ),
                  ],
                  hints: [
                    ControllerHint(
                      button: ControllerButtonGlyph.upDown,
                      label: strings.text('Scroll'),
                    ),
                    ControllerHint(button: 'B', label: strings.text('Cancel')),
                    ControllerHint(button: 'A', label: strings.text('Install')),
                  ],
                );
              },
            ),
    );
  }
}

/// Plain text: release notes come from the network and are never interpreted.
class _Notes extends ConsumerStatefulWidget {
  const _Notes(this.text);

  final String text;

  @override
  ConsumerState<_Notes> createState() => _NotesState();
}

class _NotesState extends ConsumerState<_Notes> {
  final _controller = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    ref.listenManual(releaseNotesProvider.select((s) => s?.step), (_, step) {
      if (step == null || !_controller.hasClients) return;
      final target = (step * context.style.modal.notesScrollStep).clamp(
        0.0,
        _controller.position.maxScrollExtent,
      );
      _controller.scrollTo(target, motion: context.motion);
    });
  }

  void _measure() {
    if (!mounted || !_controller.hasClients) return;
    final state = ref.read(releaseNotesProvider);
    if (state == null) return;
    final max =
        (_controller.position.maxScrollExtent /
                context.style.modal.notesScrollStep)
            .ceil();
    ref.read(modalProvider.notifier).show(state.withMaxStep(max));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: style.modal.notesMaxHeight),
      child: SingleChildScrollView(
        controller: _controller,
        padding: style.modal.messagePadding,
        child: Text(widget.text, style: style.text.bodyMuted),
      ),
    );
  }
}
