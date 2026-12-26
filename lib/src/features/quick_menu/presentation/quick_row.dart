// One line of the quick menu: full-height 1-line slider bar, compact toggle
// switch, pill picker, or segmented performance mode selector.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_labels.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_reveal.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_values.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class QuickRowItem extends ConsumerWidget {
  const QuickRowItem({
    super.key,
    required this.row,
    required this.open,
    required this.layout,
    this.hideNextLaunchNote = false,
  });

  final QuickItem row;

  /// Section expanded (Advanced or Graphics experts).
  final bool open;

  /// What decides where the row sits, for [QuickReveal].
  final Object layout;

  /// Inside a graphics engine accordion whose header already states whether
  /// changes apply live or on next launch, avoid repeating the same note on
  /// every row (blockers/obstacles still show).
  final bool hideNextLaunchNote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      quickMenuProvider.select((current) => current == row),
    );
    final style = context.style;
    final modal = style.modal;
    final strings = context.launcher.strings;
    final view = ref.watch(quickRowViewProvider((row, strings)));
    final volumeMuted =
        row == QuickRow.volume &&
        ref.watch(quickSettingsProvider.select((s) => s.volumeMuted));
    final blocked = view.blocked;
    final fraction = view.fraction;
    final toggle = view.toggle;
    final detail = hideNextLaunchNote && !blocked ? null : view.detail;
    final labelText = strings.text(quickLabel(row));
    final iconData = volumeMuted ? Icons.volume_off_rounded : quickIcon(row);

    final Widget framedChild;
    if (fraction != null) {
      framedChild = FilledLevelBar(
        fraction: fraction,
        icon: iconData,
        label: labelText,
        valueText: view.text,
        focused: highlighted,
        blocked: blocked,
        detail: detail,
      );
    } else {
      final color = blocked
          ? style.colors.onSurfaceDisabled
          : style.colors.onSurface;
      final label = Text(
        labelText,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style.text.quickRowLabel.copyWith(color: color),
      );
      final icon = Icon(
        quickIcon(row),
        color: color,
        size: modal.quickRowIconSize,
      );

      final Widget trailing;
      if (toggle != null) {
        trailing = Semantics(
          toggled: toggle,
          child: ToggleSwitch(on: toggle, compact: true, disabled: blocked),
        );
      } else {
        trailing = switch (row) {
          QuickRow.performance => const SizedBox.shrink(),
          QuickRow.advanced || QuickSectionToggle() => Icon(
            open ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
            color: highlighted ? style.colors.accent : style.colors.muted,
            size: modal.quickRowIconSize,
          ),
          QuickPin() ||
          QuickRow.audioOutput ||
          QuickRow.wireGuard ||
          QuickRow.fpsLimit ||
          QuickRow.scalingFilter ||
          QuickRow.overlay ||
          QuickRow.cpuCores ||
          QuickRow.epp ||
          QuickRow.gyroMode => _Picker(
            value: view.text,
            color: color,
            highlighted: highlighted && !blocked,
          ),
          _ => Text(
            view.text,
            style: style.text.quickValue.copyWith(color: color),
          ),
        };
      }

      final content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: row == QuickRow.performance
                ? modal.segmentHeight + modal.segmentTrackPadding.vertical
                : modal.quickLineHeight,
            child: Row(
              children: [
                icon,
                SizedBox(width: modal.quickRowIconGap),
                if (row == QuickRow.performance) ...[
                  SizedBox(width: modal.modeLabelWidth, child: label),
                  const Expanded(child: _Segments()),
                ] else ...[
                  Expanded(child: label),
                  SizedBox(width: modal.quickRowIconGap),
                  trailing,
                ],
              ],
            ),
          ),
          if (detail != null) ...[
            SizedBox(height: modal.quickBarDetailGap),
            Text(detail, style: style.text.itemDetail),
          ],
        ],
      );

      framedChild = AnimatedContainer(
        duration: context.motion.fast,
        curve: context.motion.standard,
        padding: modal.quickRowPadding,
        decoration: style.surfaces.menuRow(focused: highlighted),
        child: content,
      );
    }

    final item = Padding(
      padding: modal.quickRowMargin,
      child: FocusFrame(
        active: highlighted,
        radius: style.radii.small,
        child: framedChild,
      ),
    );
    // Touch: a first tap selects the row; on the selected row a toggle flips
    // on tap anywhere, while value/slider rows map left half to ← and right
    // half to →, like the D-pad.
    final onTouch = TouchInput.maybeOf(context);
    if (onTouch == null) return _revealed(highlighted, item);
    final tappable = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) {
        if (!highlighted ||
            row == QuickRow.advanced ||
            row is QuickSectionToggle) {
          onTouch(TouchItem(TouchArea.choice, row));
          return;
        }
        if (toggle != null) {
          onTouch(const TouchKey(NavKey.a));
          return;
        }
        final width = context.size?.width ?? 0;
        onTouch(
          TouchKey(
            details.localPosition.dx < width / 2 ? NavKey.left : NavKey.right,
          ),
        );
      },
      child: item,
    );
    return _revealed(highlighted, tappable);
  }

  Widget _revealed(bool highlighted, Widget child) =>
      QuickReveal(active: highlighted, layout: (row, layout), child: child);
}

/// Compact pill holding `‹ value ›`; chevrons stay muted at rest and light up
/// in the accent while focused.
class _Picker extends StatelessWidget {
  const _Picker({
    required this.value,
    required this.color,
    required this.highlighted,
  });

  final String value;
  final Color color;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    final chevronColor = style.settings.valueChevron(lit: highlighted);
    Widget chevron(IconData icon) =>
        Icon(icon, color: chevronColor, size: modal.pickerChevronSize);
    return Container(
      padding: modal.pickerPillPadding,
      decoration: style.surfaces.quickPickerPill(focused: highlighted),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          chevron(Icons.chevron_left_rounded),
          ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: modal.pickerValueWidth,
              maxWidth: modal.pickerValueMaxWidth,
            ),
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: style.text.quickValue.copyWith(color: color),
            ),
          ),
          chevron(Icons.chevron_right_rounded),
        ],
      ),
    );
  }
}

/// The modes the machine reports, the current one filled.
class _Segments extends ConsumerWidget {
  const _Segments();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:profiles, :current) = ref.watch(
      quickSettingsProvider.select(
        (s) => (profiles: ValueList(s.profiles), current: s.profile),
      ),
    );
    final strings = context.launcher.strings;
    return SegmentedChoice<String>(
      items: profiles,
      selected: current,
      labelBuilder: (id) => quickModeLabel(strings, id),
      targetBuilder: (id) => TouchItem(TouchArea.choice, QuickSegment(id)),
    );
  }
}
