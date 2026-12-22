// Flutter redraws every view of the engine on every frame. While the Guide
// window is up above a game, that includes the main window, which nobody can
// see: under X11 each view drawn is also read back through the CPU, 16 MB at
// 2560x1600. Conversely, once the Guide window exists, it stays attached while
// hidden and would be redrawn with every frame of the home screen. This
// binding leaves whichever view is not visible out of the frame.

import 'package:flutter/rendering.dart' show RenderView;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/app/guide_window.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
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

/// Stops sending the main view to the engine while [mainViewCovered] is set,
/// and stops sending the Guide view while it exists but is not visible.
/// Build, layout and paint go on: only the drawing of the picture is saved.
mixin CoveredMainView on WidgetsBinding {
  var _covered = false;
  var _skipping = false;

  /// Size of the last picture sent since the view is covered.
  Size? _sentSize;

  int? _guideViewId;
  var _guideVisible = false;
  var _inDrawFrame = false;
  var _guideDecided = false;
  var _skippingGuide = false;

  /// Size of the last picture sent since the Guide view is hidden.
  Size? _sentGuideSize;

  bool get mainViewCovered => _covered;

  set mainViewCovered(bool covered) {
    if (covered == _covered) return;
    _covered = covered;
    _sentSize = null;
    // What changed meanwhile was never sent.
    if (!covered) scheduleFrame();
  }

  int? get guideViewId => _guideViewId;
  bool get guideViewVisible => _guideVisible;

  /// Tracks the secondary Guide view so it is skipped while hidden. Leaving
  /// one last picture when hidden lets SurfaceTrace clear the surface, and one
  /// per new size keeps GTK from waiting on a resize.
  void setGuideView({required int? viewId, required bool visible}) {
    if (viewId == _guideViewId && visible == _guideVisible) return;
    final wasHidden = _guideViewId != null && !_guideVisible;
    _guideViewId = viewId;
    _guideVisible = visible;
    _sentGuideSize = null;
    // What changed meanwhile was never sent.
    if (viewId != null && visible && wasHidden) scheduleFrame();
  }

  /// Lets one more frame through while the Guide view is hidden (e.g. after
  /// menu state clears behind an already hidden window, so SurfaceTrace draws
  /// the empty picture).
  void flushGuideView() {
    if (_guideViewId == null || _guideVisible) return;
    _sentGuideSize = null;
  }

  @override
  void drawFrame() {
    final size = platformDispatcher.implicitView?.physicalSize;
    // One last picture when it gets covered, and one per new size: GTK waits
    // for a frame of the size of its window.
    _skipping = _covered && size == _sentSize;
    if (_covered) _sentSize = size;

    _inDrawFrame = true;
    _guideDecided = false;
    _skippingGuide = false;
    try {
      super.drawFrame();
    } finally {
      _inDrawFrame = false;
      _guideDecided = false;
      _skipping = false;
      _skippingGuide = false;
    }
  }

  @override
  Iterable<RenderView> get renderViews {
    final views = super.renderViews;
    if (_inDrawFrame && !_guideDecided) {
      final guideId = _guideViewId;
      if (guideId != null && !_guideVisible) {
        for (final view in views) {
          if (view.flutterView.viewId == guideId) {
            final size = view.flutterView.physicalSize;
            _skippingGuide = size == _sentGuideSize;
            _sentGuideSize = size;
            _guideDecided = true;
            break;
          }
        }
      } else {
        _guideDecided = true;
      }
    }
    if (!_skipping && !_skippingGuide) return views;
    final main = _skipping ? platformDispatcher.implicitView?.viewId : null;
    final guide = _skippingGuide ? _guideViewId : null;
    return views.where((view) {
      final id = view.flutterView.viewId;
      return id != main && id != guide;
    });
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
  ref.listen(
    launcherViewsProvider.select(
      (views) => (views.guideViewId, views.guideVisible),
    ),
    (_, next) => binding.setGuideView(viewId: next.$1, visible: next.$2),
    fireImmediately: true,
  );
  ref.listen(overlayProvider.select((o) => o != null), (_, open) {
    if (!open) binding.flushGuideView();
  });
  ref.listen(quickMenuProvider.select((q) => q != null), (_, open) {
    if (!open) binding.flushGuideView();
  });
  ref.onDispose(() {
    binding
      ..mainViewCovered = false
      ..setGuideView(viewId: null, visible: false);
  });
});
