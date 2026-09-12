// Layer 5 — carousel page indicator (the "• • ● • •" row under the cards).
//
// A compact, discreet row of dots showing the selected card's position within
// the current section. The active dot uses the accent colour and stretches into
// a short pill; the others are muted circles. Sizes off the responsive scale.

import 'package:flutter/material.dart';

import 'layout.dart';
import 'theme.dart';

class PageIndicator extends StatelessWidget {
  const PageIndicator({
    super.key,
    required this.count,
    required this.index,
    required this.metrics,
    required this.theme,
  });

  final int count;
  final int index;
  final ResponsiveMetrics metrics;
  final LauncherTheme theme;

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    if (count <= 1) return SizedBox(height: m.indicatorHeight);

    final dot = (m.indicatorHeight * 0.16).clamp(5.0, 12.0).toDouble();
    final gap = dot * 0.9;
    final sel = index.clamp(0, count - 1);

    return SizedBox(
      height: m.indicatorHeight,
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < count; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                margin: EdgeInsets.symmetric(horizontal: gap / 2),
                width: i == sel ? dot * 2.6 : dot,
                height: dot,
                decoration: BoxDecoration(
                  color: i == sel
                      ? theme.accent
                      : theme.muted.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(dot),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
