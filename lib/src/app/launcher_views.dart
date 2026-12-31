// Platform view composition for the optional in-game Guide window.
//
// The native embedder owns the window (layer-shell or STEAM_OVERLAY). Flutter
// owns the content and keeps it in the same engine/provider scope as the main
// view.

import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/guide_window.dart';
import 'package:switch_launcher/src/app/input/wake_shield.dart';
import 'package:switch_launcher/src/app/launcher_scope_host.dart';
import 'package:switch_launcher/src/app/motion_gate.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/app/toast_layer.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/presentation/pause_overlay.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_menu.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/features/text_entry/presentation/text_entry_layer.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';

// Keep the view service API available to existing consumers of this file.
export 'guide_window.dart';

/// Root of the shared engine's view tree. The initial state is deliberately a
/// regular single view, which is also what headless tests and non-Linux builds
/// use. The second [View] is attached only after the native side reports its id.
class LauncherViewsRoot extends ConsumerWidget {
  const LauncherViewsRoot({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mainView = ui.PlatformDispatcher.instance.implicitView;
    if (mainView == null) return child;

    final guideViewId = ref.watch(
      launcherViewsProvider.select((v) => v.viewId),
    );
    final guideView = _viewById(guideViewId);
    // A collection even for one view: swapping the root when the Guide view
    // comes would move the whole home and rebuild it as the menu opens.
    return ViewCollection(
      views: [
        View(view: mainView, child: child),
        if (guideView != null)
          View(
            key: const ValueKey('guide-flutter-view'),
            view: guideView,
            child: const GuideWindowContent(),
          ),
      ],
    );
  }

  ui.FlutterView? _viewById(int? id) {
    if (id == null) return null;
    for (final view in ui.PlatformDispatcher.instance.views) {
      if (view.viewId == id) return view;
    }
    return null;
  }
}

/// Content mounted in the secondary view. It intentionally bypasses the
/// fallback check used by the main view's copy of the menu.
class GuideWindowContent extends ConsumerWidget {
  const GuideWindowContent({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final content = Theme(
      data: ref.watch(themeProvider.select((t) => t.material)),
      child: const Directionality(
        textDirection: TextDirection.ltr,
        child: LauncherScopeHost(
          child: SizedBox.expand(child: _NativeOverlaySurface()),
        ),
      ),
    );
    // The Guide view is its own Flutter view: touches on it reach the shell
    // the same way as on the main window.
    return MotionGate(
      child: WakeShield(
        blanker: ref.watch(screenBlankerProvider),
        child: TouchInput(
          onTouch: ref.read(shellControllerProvider.notifier).touch,
          child: FocusPulseOff(child: content),
        ),
      ),
    );
  }
}

/// The menu in the window, if any, under the toasts: the main view's toast
/// layer is hidden behind the game. With no menu (a notice) the toast is alone,
/// without scrim.
class _NativeOverlaySurface extends ConsumerWidget {
  const _NativeOverlaySurface();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showExternalKeyboard = ref.watch(
      textEntryProvider.select((s) => s?.externalMode ?? false),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        _menu(ref),
        if (showExternalKeyboard)
          const Positioned.fill(child: TextEntryLayer()),
        const Positioned(left: 0, right: 0, bottom: 0, child: ToastLayer()),
      ],
    );
  }

  Widget _menu(WidgetRef ref) {
    if (ref.watch(overlayProvider) == null) {
      // The quick menu has no pause overlay behind it.
      return ref.watch(quickMenuProvider) == null
          ? const SizedBox.shrink()
          : const QuickMenu();
    }
    return const GuideOverlayContent();
  }
}
