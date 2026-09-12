// Shell orchestration layer — the input router + mode coordinator.
//
// This is the old `_LauncherAppState` logic, extracted into a Riverpod service:
// it wires input/controller streams to intents and routes navigation by mode
// (home grid · pause overlay · settings route). Its own state is a single bool
// — whether the `/settings` route is active — which decides where input goes.
// Everything else lives in the focused notifiers it drives.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../input/binding.dart';
import '../input/input_service.dart';
import '../lifecycle/app_controller.dart';
import '../lifecycle/lifecycle_state.dart';
import '../ui/focus_state.dart';
import '../ui/overlay_menu.dart';
import '../ui/settings_page.dart';
import '../ui/shell_routes.dart';
import 'config_providers.dart';
import 'input_providers.dart';
import 'sway_providers.dart';
import 'ui_state.dart';

/// The app's GoRouter: home (with pause overlay) and the Switch-style settings
/// page (§5.5). Route content is provided by Consumer containers.
final goRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, __) => const HomeContainer()),
      GoRoute(path: '/settings', builder: (_, __) => const SettingsContainer()),
    ],
  );
});

/// Whether the `/settings` route is active — the single bit of state the router
/// owns. Reading it activates the controller and wires all stream listeners.
final shellControllerProvider =
    NotifierProvider<ShellController, bool>(ShellController.new);

class ShellController extends Notifier<bool> {
  AppController? get _controller => ref.read(appControllerProvider);
  InputService get _input => ref.read(inputServiceProvider);
  GoRouter get _router => ref.read(goRouterProvider);

  bool get _atSettings => state;

  @override
  bool build() {
    // Route input and controller intents to the right place. Subscribing to the
    // service streams directly (rather than via StreamProviders) keeps every
    // event — including void activity pulses and repeated navigation edges —
    // instead of having AsyncValue dedup collapse them.
    final input = _input;
    final subs = <StreamSubscription<dynamic>>[
      input.onKey.listen(_onNav),
      input.onGuide.listen((_) => _controller?.handleGuide()),
      input.onActivity.listen((_) => _controller?.wakeDisplay()),
      input.onLearned.listen(_onLearned),
      input.onError.listen(_toast),
    ];
    final ctrl = _controller;
    if (ctrl != null) {
      subs
        ..add(ctrl.onSignal.listen(_onControllerSignal))
        ..add(ctrl.onError.listen(_toast));
    }
    ref.onDispose(() {
      for (final s in subs) {
        s.cancel();
      }
    });

    // Surface a one-time Sway-unavailable warning once the tree is up.
    final warning = ref.read(swayWarningProvider);
    if (warning != null) Future(() => _toast(warning));

    return false; // not at settings initially
  }

  void _toast(String msg) => ref.read(toastProvider.notifier).show(msg);

  // --- Navigation routing (§5.2) --------------------------------------------

  void _onNav(NavEvent e) {
    if (!e.isDown) return; // act on press edge
    if (_atSettings) {
      _onSettingsNav(e.key);
    } else if (ref.read(overlayProvider) != null) {
      _onOverlayNav(e.key);
    } else {
      _onHomeNav(e.key);
    }
  }

  void _onHomeNav(NavKey key) {
    final focus = ref.read(focusProvider.notifier);
    switch (key) {
      case NavKey.left:
        focus.left();
      case NavKey.right:
        focus.right();
      case NavKey.up:
        focus.up();
      case NavKey.down:
        focus.down();
      case NavKey.l:
      case NavKey.minus:
        focus.previousSection();
      case NavKey.r:
      case NavKey.plus:
        focus.nextSection();
      case NavKey.a:
        _confirm();
      case NavKey.b:
      case NavKey.x:
      case NavKey.y:
        break; // reserved / no-op at home in V1 (§5.2)
    }
  }

  void _onOverlayNav(NavKey key) {
    final overlay = ref.read(overlayProvider.notifier);
    switch (key) {
      case NavKey.up:
        overlay.move(-1);
      case NavKey.down:
        overlay.move(1);
      case NavKey.a:
        _confirmOverlay(ref.read(overlayProvider) ?? OverlayChoice.resume);
      case NavKey.b:
        _controller?.resume(); // B = quick resume
      default:
        break;
    }
  }

  void _onSettingsNav(NavKey key) {
    final nav = ref.read(settingsNavProvider);
    final notifier = ref.read(settingsNavProvider.notifier);
    if (nav.learning) {
      // While learning, the isolate consumes gestures exclusively; B aborts
      // (may not arrive if it's captured as the gesture first).
      if (key == NavKey.b) {
        _input.cancelLearn();
        notifier.setLearning(false);
      }
      return;
    }
    switch (key) {
      case NavKey.up:
        notifier.up();
      case NavKey.down:
        notifier.down();
      case NavKey.left:
        notifier.backToSidebar();
      case NavKey.right:
        notifier.intoContent();
      case NavKey.l:
      case NavKey.minus:
        notifier.previousCategory();
      case NavKey.r:
      case NavKey.plus:
        notifier.nextCategory();
      case NavKey.a:
        if (!nav.onContent) {
          notifier.intoContent();
        } else if (nav.row.action == SettingsRowAction.reassignGuide) {
          _input.learnNext();
          notifier.setLearning(true);
        }
      case NavKey.b:
        if (nav.onContent) {
          notifier.backToSidebar();
        } else {
          leaveSettings();
        }
      default:
        break;
    }
  }

  // --- Confirm actions ------------------------------------------------------

  void _confirm() {
    final focus = ref.read(focusProvider);
    if (focus.region == FocusRegion.tiles) {
      final entry = focus.selectedEntry;
      if (entry == null) return;
      final ctrl = _controller;
      if (ctrl == null) {
        _toast('Cannot launch: Sway IPC unavailable.');
        return;
      }
      ctrl.launch(entry);
    } else {
      _onDockAction(focus.selectedDock);
    }
  }

  void _confirmOverlay(OverlayChoice choice) {
    switch (choice) {
      case OverlayChoice.resume:
        _controller?.resume();
      case OverlayChoice.quit:
        _controller?.closeActive();
      case OverlayChoice.settings:
        openSettings();
    }
  }

  void _onDockAction(DockAction action) {
    if (action == DockAction.settings) {
      openSettings();
      return;
    }
    // V1: the remaining dock actions are placeholders (§5.1 — full sections
    // land in M6).
    _toast('Dock action: ${action.name} (not implemented in V1)');
  }

  // --- Settings route + learning mode (§5.5, §7) ----------------------------

  void openSettings() {
    ref.read(settingsNavProvider.notifier).enter();
    ref.read(overlayProvider.notifier).hide(); // hide pause overlay in settings
    state = true;
    _input.rescan(); // refresh the "detected controllers" count
    _router.go('/settings');
  }

  void leaveSettings({bool showOverlay = true}) {
    final nav = ref.read(settingsNavProvider);
    if (nav.learning) _input.cancelLearn();
    ref.read(settingsNavProvider.notifier).setLearning(false);
    state = false;
    _router.go('/');
    // If an app is still paused underneath, bring its pause overlay back.
    if (showOverlay && _controller?.state == LifecycleState.paused) {
      ref.read(overlayProvider.notifier).show(OverlayChoice.resume);
    }
  }

  void _onControllerSignal(ControllerSignal s) {
    switch (s) {
      case ControllerSignal.pausedOverlay:
        if (_atSettings) leaveSettings(showOverlay: false);
        ref.read(overlayProvider.notifier).show(OverlayChoice.resume);
      case ControllerSignal.home:
      case ControllerSignal.error:
        ref.read(overlayProvider.notifier).hide();
      case ControllerSignal.launching:
        break;
    }
  }

  Future<void> _onLearned(Binding learned) async {
    if (!ref.read(settingsNavProvider).learning) {
      return; // stray event from an aborted session
    }
    // Apply live (guide + any configured keyboard fallbacks stay active).
    final settings = ref.read(settingsProvider);
    _input.setBindings([
      learned,
      for (final b in settings.fallbackBindings) Binding.decode(b),
    ]);
    // Persist, touching only the guide_binding line (§7); updates config state
    // so the settings screen reflects the new binding.
    try {
      await ref.read(configProvider.notifier).saveGuideBinding(learned);
    } catch (e) {
      _toast('Guide learned but could not be saved: $e');
    }
    ref.read(settingsNavProvider.notifier).setLearning(false);
    _toast('Guide set to: ${learned.describe()}');
  }
}
