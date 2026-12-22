// What stops the launcher's pages from working behind a game.

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/providers/ui_visibility_providers.dart';

/// Tells what moves by itself below (clocks, animated images) to stop while an
/// application hides the launcher. Nothing is unmounted: selection and scroll
/// are there on the way back.
///
/// Read by the few widgets concerned rather than one [TickerMode] around the
/// pages: Riverpod pauses its subscriptions under a disabled one and, resumed
/// mid-build after a change, recomputes providers while the tree is building.
/// An idle subscription costs nothing anyway.
class FreezeWhenHidden extends ConsumerWidget {
  const FreezeWhenHidden({super.key, required this.child});

  final Widget child;

  /// False without a [FreezeWhenHidden] above, as in the Guide window.
  static bool frozen(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Frozen>()?.frozen ?? false;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      _Frozen(frozen: ref.watch(launcherUiHiddenProvider), child: child);
}

class _Frozen extends InheritedWidget {
  const _Frozen({required this.frozen, required super.child});

  final bool frozen;

  @override
  bool updateShouldNotify(_Frozen oldWidget) => frozen != oldWidget.frozen;
}
