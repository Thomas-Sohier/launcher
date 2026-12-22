// Flutter redraws every view of the engine on every frame. While the Guide
// window is up above a game, that includes the main window, which nobody can
// see: under X11 each view drawn is also read back through the CPU, 16 MB at
// 2560x1600. This binding leaves the covered window out.

import 'package:flutter/rendering.dart' show RenderView;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/app/guide_window.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';

class LauncherBinding extends WidgetsFlutterBinding with CoveredMainView {
  LauncherBinding._();

  static void ensureInitialized() {
    if (_created) return;
    _created = true;
    LauncherBinding._();
  }

  static var _created = false;
}

/// Stops sending the main view to the engine while [mainViewCovered] is set.
/// Build, layout and paint go on: only the drawing of the picture is saved.
mixin CoveredMainView on WidgetsBinding {
  var _covered = false;
  var _skipping = false;

  /// Size of the last picture sent since the view is covered.
  Size? _sentSize;

  bool get mainViewCovered => _covered;

  set mainViewCovered(bool covered) {
    if (covered == _covered) return;
    _covered = covered;
    _sentSize = null;
    // What changed meanwhile was never sent.
    if (!covered) scheduleFrame();
  }

  @override
  void drawFrame() {
    final size = platformDispatcher.implicitView?.physicalSize;
    // One last picture when it gets covered, and one per new size: GTK waits
    // for a frame of the size of its window.
    _skipping = _covered && size == _sentSize;
    if (_covered) _sentSize = size;
    try {
      super.drawFrame();
    } finally {
      _skipping = false;
    }
  }

  @override
  Iterable<RenderView> get renderViews {
    final views = super.renderViews;
    if (!_skipping) return views;
    final main = platformDispatcher.implicitView?.viewId;
    return views.where((view) => view.flutterView.viewId != main);
  }
}

/// The compositor shows an application, with the Guide window drawn above it.
/// Not when the launcher is what shows behind the menu.
final mainViewCoveredProvider = Provider<bool>(
  (ref) =>
      ref.watch(applicationInFrontProvider) &&
      ref.watch(
        launcherViewsProvider.select(
          (views) => views.guideViewId != null && views.guideVisible,
        ),
      ),
);

/// Read once at startup; lives as long as the application.
final coveredMainViewProvider = Provider<void>((ref) {
  final binding = WidgetsBinding.instance;
  if (binding is! CoveredMainView) return;
  ref.listen(
    mainViewCoveredProvider,
    (_, covered) => binding.mainViewCovered = covered,
    fireImmediately: true,
  );
  ref.onDispose(() => binding.mainViewCovered = false);
});
