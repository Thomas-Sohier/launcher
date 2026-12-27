// The layout of one settings row.

import 'package:launcher_ui/src/theme/launcher_motion.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:launcher_ui/src/theme/lucide_icons.dart';
import 'package:launcher_ui/src/widgets/focus_frame.dart';
import 'package:material_ui/material_ui.dart';

/// One settings row: label, description, and [value] at the end.
class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.label,
    this.description,
    this.leadingIcon,
    this.badge,
    required this.selected,
    this.enabled = true,
    this.showRule = true,
    this.navigates = false,
    this.flexibleValue = false,
    required this.value,
  });

  final String label;

  /// Line under the label; the caller passes it only when it should show.
  final String? description;

  /// Optional icon shown before the label.
  final IconData? leadingIcon;

  /// Optional status badge displayed beside the label.
  final Widget? badge;

  final bool selected;
  final bool enabled;

  /// Hairline under the row; left out before a section heading and at the
  /// end of the list.
  final bool showRule;

  /// The row opens another view: a chevron follows the value.
  final bool navigates;

  final Widget value;

  /// The value may be long: it gets half of the row and is ellipsised there
  /// instead of pushing the label.
  final bool flexibleValue;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final metrics = style.settings;
    return Opacity(
      opacity: enabled ? 1 : metrics.disabledRowOpacity,
      child: Container(
        decoration: showRule ? style.surfaces.rowRule : null,
        padding: metrics.rowMargin,
        child: FocusFrame(
          active: selected,
          radius: style.radii.row,
          child: AnimatedContainer(
            duration: context.motion.fast,
            constraints: BoxConstraints(minHeight: metrics.rowHeight),
            padding: metrics.rowPadding,
            decoration: style.surfaces.listRow(focused: selected),
            child: Row(
              children: [
                if (leadingIcon case final icon?) ...[
                  Icon(
                    icon,
                    size: metrics.valueChevronSize,
                    color: selected ? style.colors.accent : style.colors.muted,
                  ),
                  SizedBox(width: metrics.valuePartGap),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (badge case final badge?)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: style.text.listItem,
                              ),
                            ),
                            SizedBox(width: metrics.valuePartGap),
                            badge,
                          ],
                        )
                      else
                        Text(label, style: style.text.listItem),
                      if (description case final description?)
                        Text(description, style: style.text.bodyMuted),
                    ],
                  ),
                ),
                if (flexibleValue) ...[
                  SizedBox(width: metrics.rowActionGap),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: value,
                    ),
                  ),
                ] else
                  value,
                if (navigates)
                  Icon(
                    LucideIcons.chevronRight,
                    size: metrics.navigateChevronSize,
                    color: style.colors.muted,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
