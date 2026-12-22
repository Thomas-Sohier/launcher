// What the theme needs from the application: the identity and the interface
// size. The application mounts it; [LauncherStyleScope] reads it.

import 'package:flutter/widgets.dart';
import 'package:launcher_ui/src/theme/launcher_theme.dart';
import 'package:launcher_ui/src/widgets/focus_feedback.dart';

class LauncherUiScope extends InheritedWidget {
  const LauncherUiScope({
    super.key,
    required this.theme,
    this.uiScale = 1,
    this.feedback,
    required super.child,
  });

  /// Carries the press and bump signals to the focused frame; null: none.
  final FocusFeedback? feedback;

  final LauncherTheme theme;

  /// Multiplies every screen's height-based unit (1 = 100 %).
  final double uiScale;

  static LauncherUiScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<LauncherUiScope>();
    assert(
      scope != null,
      'No LauncherUiScope above ${context.widget.runtimeType}: '
      'the application mounts one at the root of each view.',
    );
    return scope!;
  }

  @override
  bool updateShouldNotify(LauncherUiScope oldWidget) =>
      theme != oldWidget.theme ||
      uiScale != oldWidget.uiScale ||
      feedback != oldWidget.feedback;
}
