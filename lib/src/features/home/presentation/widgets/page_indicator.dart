// Layer 5 — carousel page indicator (the "• • ● • •" row under the cards).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

class PageIndicator extends ConsumerWidget {
  const PageIndicator({
    super.key,
    this.count,
    required this.indicatorHeight,
  });

  final int? count;
  final double indicatorHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 🎯 Décomposition explicite pour garantir un 'int' non-nullable
    final sectionCount = ref.watch(
      focusProvider.select((s) => s.currentSection?.entries.length ?? 0),
    );
    final int totalCount = count ?? sectionCount;

    if (totalCount <= 1) {
      return SizedBox(height: indicatorHeight);
    }

    final dot = (indicatorHeight * 0.16).clamp(5.0, 12.0).toDouble();
    final gap = dot * 0.9;

    return SizedBox(
      height: indicatorHeight,
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < totalCount; i++)
              _Dot(
                index: i,
                dotSize: dot,
                gap: gap,
              ),
          ],
        ),
      ),
    );
  }
}

/// Pastille individuelle.
/// Se reconstruit UNIQUEMENT si elle devient active ou inactive.
class _Dot extends ConsumerWidget {
  const _Dot({
    required this.index,
    required this.dotSize,
    required this.gap,
  });

  final int index;
  final double dotSize;
  final double gap;

  static const _duration = Duration(milliseconds: 220);
  static const _curve = Curves.easeOutCubic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSelected = ref.watch(
      focusProvider.select((s) => s.tileIndex == index),
    );

    final accent = ref.watch(launcherThemeProvider.select((t) => t.accent));
    final muted = ref.watch(launcherThemeProvider.select((t) => t.muted));

    return RepaintBoundary(
      child: AnimatedContainer(
        duration: _duration,
        curve: _curve,
        margin: EdgeInsets.symmetric(horizontal: gap / 2),
        width: isSelected ? dotSize * 2.6 : dotSize,
        height: dotSize,
        decoration: BoxDecoration(
          color: isSelected ? accent : muted.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(dotSize),
        ),
      ),
    );
  }
}
