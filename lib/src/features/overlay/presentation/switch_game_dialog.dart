// The "switch game" list of the Guide menu: the last launched applications,
// cover and title. Picking one opens the close-session confirmation.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/session_switch/models/switch_game_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/app_artwork.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/modal_panel.dart';

final switchGameProvider = modalSliceProvider<SwitchGameState>();

class SwitchGameDialog extends ConsumerWidget {
  const SwitchGameDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // `moved` keeps the same list: a new selection does not notify this.
    final candidates = ref.watch(
      switchGameProvider.select((state) => state?.candidates),
    );
    if (candidates == null) return const SizedBox.shrink();
    return ModalScope(builder: (context) => _panel(context, candidates));
  }

  Widget _panel(BuildContext context, List<CatalogApplication> candidates) {
    final strings = context.launcher.strings;
    final style = context.style;
    final modal = style.modal;
    return ModalPanel(
      panelKey: const ValueKey('switch-game-dialog'),
      header: ModalHeader(
        icon: Icons.swap_horiz_rounded,
        title: strings.text('Switch game'),
      ),
      body: [
        SizedBox(height: modal.itemInset),
        for (final (index, application) in candidates.indexed)
          Touchable(
            target: TouchItem(TouchArea.choice, index),
            child: _CandidateRow(index: index, application: application),
          ),
      ],
      hints: [
        ControllerHint(button: 'B', label: strings.text('Back')),
        ControllerHint(button: 'A', label: strings.text('OK')),
      ],
    );
  }
}

class _CandidateRow extends ConsumerWidget {
  const _CandidateRow({required this.index, required this.application});

  final int index;
  final CatalogApplication application;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      switchGameProvider.select((state) => state?.selected == index),
    );
    final style = context.style;
    final modal = style.modal;
    return ModalMenuItem(
      leading: AppArtwork(
        artwork: application.artwork,
        width: modal.coverRowSize,
        height: modal.coverRowSize,
        borderRadius: style.radii.borderSmall,
        fallback: SizedBox.square(
          dimension: modal.coverRowSize,
          child: Icon(
            Icons.videogame_asset_rounded,
            color: style.colors.accent,
            size: modal.itemIconSize,
          ),
        ),
      ),
      label: application.title,
      height: modal.coverRowHeight,
      highlighted: highlighted,
    );
  }
}
