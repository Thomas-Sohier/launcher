// Ambient presentation values: theme, translations, the assets root and the
// interface size chosen in Settings.
//
// Nearly every widget needs them and they change only with the configuration,
// so they travel through the tree instead of through constructors. Riverpod
// stops at `LauncherScopeHost` (`app/launcher_scope_host.dart`), mounted by the
// route containers and the Guide view; below it, widgets read `context.launcher`.

import 'package:flutter/widgets.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/i18n/strings.dart';

class LauncherScope extends InheritedWidget {
  /// Also mounts the [LauncherUiScope] the theme reads.
  LauncherScope({
    super.key,
    required this.theme,
    required this.strings,
    required this.assetsRoot,
    this.uiScale = 1,
    this.feedback,
    required Widget child,
  }) : super(
         child: LauncherUiScope(
           theme: theme,
           uiScale: uiScale,
           feedback: feedback,
           child: child,
         ),
       );

  /// Press and bump signals for the focus frames.
  final FocusFeedback? feedback;

  final LauncherTheme theme;
  final AppStrings strings;

  /// Directory that relative artwork and background paths resolve against.
  final String assetsRoot;

  /// Multiplies every screen's height-based unit (1 = 100 %).
  final double uiScale;

  static LauncherScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<LauncherScope>();
    assert(
      scope != null,
      'No LauncherScope above ${context.widget.runtimeType}: '
      'mount a LauncherScopeHost (route containers and the Guide view do).',
    );
    return scope!;
  }

  @override
  bool updateShouldNotify(LauncherScope oldWidget) =>
      theme != oldWidget.theme ||
      strings.language != oldWidget.strings.language ||
      assetsRoot != oldWidget.assetsRoot ||
      uiScale != oldWidget.uiScale ||
      feedback != oldWidget.feedback;
}

extension LauncherScopeContext on BuildContext {
  LauncherScope get launcher => LauncherScope.of(this);
}
