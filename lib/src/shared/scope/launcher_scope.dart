// Ambient presentation values: theme, translations, the assets root and the
// interface size chosen in Settings.
//
// Nearly every widget needs them and they change only with the configuration,
// so they travel through the tree instead of through constructors. Riverpod
// stops at [LauncherScopeHost], mounted by the route containers and the Guide
// view; below it, widgets read `context.launcher`.

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/feedback_providers.dart';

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

/// Feeds [LauncherScope] from the configuration providers.
class LauncherScopeHost extends ConsumerWidget {
  const LauncherScopeHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => LauncherScope(
    theme: ref.watch(themeProvider),
    strings: ref.watch(stringsProvider),
    assetsRoot: ref.watch(assetsRootProvider),
    uiScale: ref.watch(settingsProvider.select((s) => s.uiScale)),
    feedback: ref.watch(focusFeedbackProvider),
    child: child,
  );
}

/// Shell of a full-screen route: the scope host plus a [Scaffold] painted with
/// the theme background. Only the background colour is watched, so an accent
/// or metric change does not rebuild the root.
class LauncherRouteScaffold extends ConsumerWidget {
  const LauncherRouteScaffold({super.key, required this.body});

  final Widget body;

  @override
  Widget build(BuildContext context, WidgetRef ref) => LauncherScopeHost(
    child: Scaffold(
      backgroundColor: ref.watch(
        themeProvider.select((t) => t.colors.background),
      ),
      body: body,
    ),
  );
}
