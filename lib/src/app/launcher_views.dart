// Platform view composition for the optional in-game Guide window.
//
// The Linux runner owns the GTK/layer-shell toplevel. Flutter owns the
// content and keeps it in the same engine/provider scope as the main view.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/app/guide_window.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/overlay/presentation/overlay_menu.dart';
import 'package:switch_launcher/src/features/power/presentation/power_confirm_dialog.dart';
import 'package:switch_launcher/src/features/power/presentation/power_menu.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_menu.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';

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
    ref.listen<OverlayChoice?>(overlayProvider, (_, choice) {
      final views = ref.read(launcherViewsProvider.notifier);
      unawaited(choice == null ? views.hideGuide() : views.showGuide());
    });

    final mainView = ui.PlatformDispatcher.instance.implicitView;
    if (mainView == null) return child;

    final viewState = ref.watch(launcherViewsProvider);
    final guideView = _viewById(viewState.guideViewId);
    final main = View(view: mainView, child: child);
    if (guideView == null) return main;

    return ViewCollection(
      views: [
        main,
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
      data: ref.watch(themeProvider).material,
      child: const Directionality(
        textDirection: TextDirection.ltr,
        child: LauncherScopeHost(
          child: SizedBox.expand(child: _NativeOverlaySurface()),
        ),
      ),
    );
    // The Guide view is its own Flutter view: touches on it reach the shell
    // the same way as on the main window.
    return TouchInput(
      onTouch: ref.read(shellControllerProvider.notifier).touch,
      child: content,
    );
  }
}

class _NativeOverlaySurface extends ConsumerWidget {
  const _NativeOverlaySurface();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(overlayProvider) == null) {
      // The quick menu has no pause overlay behind it.
      return ref.watch(quickMenuProvider) == null
          ? const SizedBox.shrink()
          : const QuickMenu();
    }
    final snapshot = ref.watch(lifecycleSnapshotProvider).value;
    final active = ref.read(appControllerProvider)?.active;
    final title = snapshot?.title ?? active?.entry.title ?? '';
    return Stack(
      fit: StackFit.expand,
      children: [
        OverlayMenu(appTitle: title, artwork: active?.entry.artwork),
        // The Guide menu's Power row opens the dock's modal. It has to live in
        // this view: it is the surface the player sees, the home view is under
        // the paused application.
        const PowerMenu(),
        const PowerConfirmDialog(),
      ],
    );
  }
}
