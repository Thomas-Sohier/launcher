// Whether what moves by itself below should stop: an application hides it.

import 'package:flutter/widgets.dart';

/// Mounted above the pages by `FreezeWhenHidden`.
class FreezeScope extends InheritedWidget {
  const FreezeScope({super.key, required this.frozen, required super.child});

  final bool frozen;

  /// False without a [FreezeScope] above, as in the Guide window.
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FreezeScope>()?.frozen ??
      false;

  @override
  bool updateShouldNotify(FreezeScope oldWidget) => frozen != oldWidget.frozen;
}
