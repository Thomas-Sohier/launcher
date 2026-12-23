// Small pill badge used for status labels ("Modified", "Global", "Battery eco").

import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:material_ui/material_ui.dart';

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.label, this.muted = false});

  final String label;

  /// Neutral subtle tone when true; accent highlight when false.
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    return Container(
      padding: modal.chipPadding,
      decoration: muted ? style.surfaces.mutedChip : style.surfaces.accentChip,
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style.text.chipLabel.copyWith(
          color: muted ? style.colors.muted : style.colors.accent,
        ),
      ),
    );
  }
}
