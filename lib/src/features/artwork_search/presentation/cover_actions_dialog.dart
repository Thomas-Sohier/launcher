// Intermediate modal opened from "Cover & game info" on an application page:
// lets the user search online (cover + metadata by title/ID), pick a local
// image file, or reset a custom cover.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_scope_host.dart';
import 'package:switch_launcher/src/features/artwork_search/models/cover_actions_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

final coverActionsModalProvider = modalSliceProvider<CoverActionsState>();

class CoverActionsDialog extends ConsumerWidget {
  const CoverActionsDialog({super.key});

  static const _icons = <CoverAction, IconData>{
    CoverAction.searchOnline: LucideIcons.search,
    CoverAction.targetGame: LucideIcons.info,
    CoverAction.chooseLocalFile: LucideIcons.image,
    CoverAction.resetCover: LucideIcons.rotateCcw,
  };

  static const _labels = <CoverAction, String>{
    CoverAction.searchOnline: 'Search game online',
    CoverAction.targetGame: 'Target a game (title or ID)',
    CoverAction.chooseLocalFile: 'Choose a local image…',
    CoverAction.resetCover: 'Reset custom cover',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(coverActionsModalProvider);
    return ModalPresence(
      child: state == null
          ? null
          : LauncherScopeHost(
              child: Material(
                type: MaterialType.transparency,
                child: ModalScope(builder: (context) => _panel(context, state)),
              ),
            ),
    );
  }

  Widget _panel(BuildContext context, CoverActionsState state) {
    final strings = context.launcher.strings;
    final style = context.style;
    final modal = style.modal;
    return ModalPanel(
      narrow: true,
      header: ModalHeader(
        leading: Icon(
          LucideIcons.info,
          size: modal.headerIconSize,
          color: style.colors.accent,
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.text('Game info'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.consoleDialogTitle,
            ),
            SizedBox(height: modal.titleGap),
            Text(
              state.target.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.consoleRowDescription,
            ),
          ],
        ),
      ),
      body: [
        SizedBox(height: modal.dialogInset),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: modal.dialogInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, action) in state.rows.indexed) ...[
                if (index > 0) SizedBox(height: modal.dialogRowGap),
                ConsoleActionRow(
                  icon: _icons[action] ?? LucideIcons.circle,
                  label: strings.text(_labels[action] ?? ''),
                  focused: state.selected == action,
                  destructive: action == CoverAction.resetCover,
                ),
              ],
            ],
          ),
        ),
      ],
      hints: [
        ControllerHint(button: 'A', label: strings.text('Select')),
        ControllerHint(button: 'B', label: strings.text('Close')),
      ],
    );
  }
}
