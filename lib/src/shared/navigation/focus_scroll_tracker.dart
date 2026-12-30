// Shared scroll-to-focused helper for controller-driven scrollable pages.
// Owns a [ScrollController] and lazily allocated [GlobalKey]s with automatic
// pruning when row counts shrink or reset.

import 'package:flutter/rendering.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Tracks a [ScrollController] and per-index [GlobalKey]s so keyboard/gamepad
/// navigation can reliably bring the focused item into view.
final class FocusScrollTracker {
  FocusScrollTracker({ScrollController? controller})
    : controller = controller ?? ScrollController();

  final ScrollController controller;
  final Map<int, GlobalKey> _keys = {};
  List<GlobalKey> _rowKeyList = const [];

  /// Number of currently cached item keys (useful for lifecycle checks).
  int get keyCount => _keys.length;

  /// Returns the stable [GlobalKey] for [index], creating it on demand.
  GlobalKey keyFor(int index) => _keys.putIfAbsent(index, GlobalKey.new);

  /// Returns the cached [GlobalKey] for [index], or `null` if none exists.
  GlobalKey? keyOrNull(int index) => _keys[index];

  /// Returns a stable list of exactly [count] keys backed by this tracker.
  ///
  /// Reuses the same list instance when [count] is unchanged so inherited
  /// widgets comparing by identity do not trigger spurious rebuilds.
  List<GlobalKey> keysForCount(int count) {
    if (count <= 0) {
      resetKeys();
      return _rowKeyList;
    }
    if (_rowKeyList.length != count) {
      pruneTo(count);
      _rowKeyList = List<GlobalKey>.generate(count, keyFor, growable: false);
    }
    return _rowKeyList;
  }

  /// Drops cached keys outside `[0, itemCount)`.
  void pruneTo(int itemCount) {
    if (itemCount <= 0) {
      resetKeys();
      return;
    }
    _keys.removeWhere((index, _) => index < 0 || index >= itemCount);
    if (_rowKeyList.length > itemCount) {
      _rowKeyList = _rowKeyList.sublist(0, itemCount);
    }
  }

  /// Clears all cached keys (for example when filters or page identity change).
  void resetKeys() {
    _keys.clear();
    _rowKeyList = const [];
  }

  /// Reveals [index] inside the scrollable owned by [controller].
  ///
  /// When [topOnFirst] is true and [index] equals [firstIndex] (default `0`),
  /// the scroll jumps/animates back to offset `0` so the page header stays
  /// visible. For lazy lists (`ListView.builder`) where [index] may not be
  /// built yet, pass [fallbackItemCount] to estimate the scroll position.
  void scrollTo(
    int? index, {
    required BuildContext context,
    required bool animate,
    double alignment = .35,
    bool topOnFirst = true,
    int firstIndex = 0,
    int? fallbackItemCount,
  }) {
    if (!context.mounted || !controller.hasClients || index == null) return;
    if (fallbackItemCount != null && fallbackItemCount <= 0) return;

    final motion = animate
        ? context.motion
        : const LauncherMotion(enabled: false);
    final target = _keys[index]?.currentContext;
    if (topOnFirst && index <= firstIndex) {
      if (index == 0 || !_overflowsFromTop(target)) {
        controller.scrollTo(0, motion: motion);
        return;
      }
    }

    if (target != null && target.mounted) {
      Scrollable.ensureVisible(
        target,
        alignment: alignment,
        duration: motion.medium,
        curve: motion.standard,
      );
      return;
    }

    if (fallbackItemCount != null && fallbackItemCount > 1) {
      final maxScroll = controller.position.maxScrollExtent;
      if (maxScroll <= 0) return;
      final clamped = index.clamp(0, fallbackItemCount - 1);
      final targetOffset = (maxScroll * (clamped / (fallbackItemCount - 1)))
          .clamp(0.0, maxScroll);
      controller.scrollTo(targetOffset, motion: motion);
    }
  }

  static bool _overflowsFromTop(BuildContext? target) {
    if (target == null || !target.mounted) return false;
    final box = target.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return false;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return false;
    return viewport.getOffsetToReveal(box, 1.0).offset > 0;
  }

  /// Disposes the underlying [ScrollController] and clears cached keys.
  void dispose() {
    resetKeys();
    controller.dispose();
  }
}
