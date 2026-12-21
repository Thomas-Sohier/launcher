// Layer 5 — the selected tile's title, shared by the row and the folder grid.
//
// The band is fixed (it never rides the scroll transform): the title is
// centred on its tile and only shifted as far as needed to stay inside the
// safe area.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';

class TileTitleBand extends StatelessWidget {
  const TileTitleBand({
    super.key,
    required this.node,
    required this.anchorX,
    required this.tileWidth,
    required this.safeInset,
    required this.height,
    required this.visible,
  });

  final CatalogNode node;

  /// Centre X of the selected tile, in the band's coordinates.
  final double anchorX;
  final double tileWidth;
  final double safeInset;
  final double height;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final home = context.style.home;
    return SizedBox(
      height: height,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: home.dockAnimation,
        child: CustomSingleChildLayout(
          delegate: _TitleLayout(
            anchorX: anchorX,
            tileWidth: tileWidth,
            safeInset: safeInset,
          ),
          child: SelectedTitle(node: node),
        ),
      ),
    );
  }
}

class _TitleLayout extends SingleChildLayoutDelegate {
  const _TitleLayout({
    required this.anchorX,
    required this.tileWidth,
    required this.safeInset,
  });

  final double anchorX;
  final double tileWidth;
  final double safeInset;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final max = math.max(
      0.0,
      math.min(tileWidth * 2.6, constraints.maxWidth - 2 * safeInset),
    );
    return BoxConstraints(maxWidth: max, maxHeight: constraints.maxHeight);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final lo = safeInset;
    final hi = math.max(lo, size.width - safeInset - childSize.width);
    final x = (anchorX - childSize.width / 2).clamp(lo, hi).toDouble();
    // Same vertical bias as the former Alignment(0, .1).
    final y = (size.height - childSize.height) * .55;
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(covariant _TitleLayout old) =>
      old.anchorX != anchorX ||
      old.tileWidth != tileWidth ||
      old.safeInset != safeInset;
}

class SelectedTitle extends StatelessWidget {
  const SelectedTitle({super.key, required this.node});

  final CatalogNode node;

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final home = context.style.home;
    final node = this.node;
    final detail = node is CatalogFolder
        ? scope.strings.applicationCount(node.children.length)
        : node.subtitle;
    return Text.rich(
      TextSpan(
        text: node.title,
        children: [
          if (detail != null && detail.isNotEmpty)
            TextSpan(text: '  $detail', style: home.selectedSubtitle),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: home.selectedTitle,
    );
  }
}
