// The single modal slot of the launcher.
//
// Power, the tile Options and the close-session prompt used to be three
// independent `null`-or-state notifiers, and every place that opened one had
// to remember to close the other two. They now share one slot: opening a modal
// replaces the previous one, so "only one modal owns the surface" holds by
// construction. Each feature keeps its own state type and exposes a derived,
// read-only provider for its widget.

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// State of a modal drawn above the home or Guide surface. While one is up it
/// owns the input; the shell routes keys to it by its type.
abstract interface class LauncherModal {}

final modalProvider = NotifierProvider<ModalNotifier, LauncherModal?>(
  ModalNotifier.new,
);

class ModalNotifier extends Notifier<LauncherModal?> {
  @override
  LauncherModal? build() => null;

  /// Opens [modal], replacing whichever one was up; also used to move a
  /// modal's own selection.
  void show(LauncherModal modal) => state = modal;

  void hide() => state = null;
}

/// [current] moved by [delta] in [order], wrapping at both ends.
T cycleChoice<T>(List<T> order, T current, int delta) =>
    order[(order.indexOf(current) + delta) % order.length];

/// Read-only view of the modal slot when it holds a [T], `null` otherwise.
Provider<T?> modalSliceProvider<T extends LauncherModal>() =>
    Provider<T?>((ref) {
      final modal = ref.watch(modalProvider);
      return modal is T ? modal : null;
    });
