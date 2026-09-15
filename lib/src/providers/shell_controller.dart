// Shell orchestration layer — the input router + mode coordinator.
//
// This is the old `_LauncherAppState` logic, extracted into a Riverpod service:
// it wires input/controller streams to intents and routes navigation by mode
// (home grid · pause overlay · settings route). Its own state is a single enum
// — whether the shell is in home or settings mode.
// Everything else lives in the focused notifiers it drives.

import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/router.dart';
import 'package:switch_launcher/src/app/shell_mode.dart';
import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/sway_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// Modes principaux d'affichage du shell.

/// État du Shell : pilote le mode actuel et coordonne les entrées manette.
final shellControllerProvider =
    NotifierProvider<ShellController, ShellMode>(ShellController.new);

class ShellController extends Notifier<ShellMode> {
  AppController? get _controller => ref.read(appControllerProvider);
  InputService get _input => ref.read(inputServiceProvider);
  GoRouter get _router => ref.read(goRouterProvider);

  // Horodatage pour éviter les doubles déclenchements involontaires (debounce bouton A)
  int _lastConfirmTime = 0;
  static const int _confirmCooldownMs = 300;

  @override
  ShellMode build() {
    final input = _input;
    final subs = <StreamSubscription<dynamic>>[
      input.onKey.listen(_onNav, onError: (e) => _toast('Input error: $e')),
      // Guide is a diagnostic input while the Controllers route is visible;
      // it must not trigger the global lifecycle action behind that page.
      input.onGuide.listen((_) {
        if (state != ShellMode.controllers) _controller?.handleGuide();
      }),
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

    // Avertissement Sway après initialisation
    final warning = ref.read(swayWarningProvider);
    if (warning != null) {
      scheduleMicrotask(() => _toast(warning));
    }

    return ShellMode.home;
  }

  void _toast(String msg) => ref.read(toastProvider.notifier).show(msg);

  // --- Routage des entrées Gamepad (§5.2) ------------------------------------

  void _onNav(NavEvent e) {
    if (!e.isDown) return; // Uniquement sur le front montant (press edge)
    navigate(e.key);
  }

  /// Shared entry point for gamepad events and foreground keyboard shortcuts.
  void navigate(NavKey key) {
    // Une application au premier plan possède la navigation de la manette;
    // le menu caché ne doit pas recevoir ses directions.
    if (state == ShellMode.home &&
        ref.read(overlayProvider) == null &&
        _controller?.state.isActive == true) {
      return;
    }
    // Hiérarchie modale stricte
    if (state == ShellMode.settings) {
      _onSettingsNav(key);
    } else if (state == ShellMode.controllers) {
      _onControllersNav(key);
    } else if (ref.read(overlayProvider) != null) {
      _onOverlayNav(key);
    } else {
      _onHomeNav(key);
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
        _throttledConfirm();
      case NavKey.b:
        focus.back();
      case NavKey.x:
      case NavKey.y:
        break; // Réservé / sans effet sur l'accueil (§5.2)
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
        _controller?.resume(); // Touche B = reprise rapide
      default:
        break;
    }
  }

  void _onControllersNav(NavKey key) {
    final nav = ref.read(controllersNavigationProvider.notifier);
    final navigation = ref.read(controllersNavigationProvider);
    switch (key) {
      case NavKey.up:
        nav.up();
      case NavKey.down:
        nav.down();
      case NavKey.a:
        if (ref.read(controllersDevicesProvider).isEmpty) {
          _toast('No controllers detected.');
        } else if (navigation.testingDevicePath != null) {
          // A is the primary action in the diagnostic panel.
          nav.startGuideLearning();
          _input.learnNext();
        } else {
          nav.startTest();
        }
      case NavKey.b:
        if (navigation.learningGuide) {
          _input.cancelLearn();
          nav.stopGuideLearning();
        } else if (navigation.testingDevicePath != null) {
          // B is intentionally left available to the raw input diagnostic.
          // Select (minus) is the explicit close action in test mode.
          break;
        } else {
          leaveControllers();
        }
      case NavKey.minus:
        if (navigation.learningGuide) {
          _input.cancelLearn();
          nav.stopGuideLearning();
        } else if (navigation.testingDevicePath != null) {
          nav.stopTest();
        }
      case NavKey.x:
        try {
          _input.rescan();
        } catch (exception) {
          ref.read(controllersErrorProvider.notifier).report(exception);
        }
      default:
        break;
    }
  }

  void _onSettingsNav(NavKey key) {
    final nav = ref.read(settingsNavProvider);
    final notifier = ref.read(settingsNavProvider.notifier);

    if (nav.pairing) return;

    if (nav.learning) {
      // En apprentissage, l'Isolate capture les touches; B annule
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
        } else {
          switch (nav.row.action) {
            case final action?:
              // SettingsActions owns persistence, Moonlight and learning side effects.
              unawaited(ref.read(settingsActionsProvider).execute(action));
            case null:
              break;
          }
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

  // --- Confirmations & Anti-Rebond -------------------------------------------

  void _throttledConfirm() {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastConfirmTime < _confirmCooldownMs) {
      return; // Anti-double-clic gamepad
    }
    _lastConfirmTime = now;
    _confirm();
  }

  void _confirm() {
    final focus = ref.read(focusProvider);
    if (focus.region == FocusRegion.tiles) {
      if (focus.selectedNode is CatalogFolder) {
        ref.read(focusProvider.notifier).openSelectedFolder();
        return;
      }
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
    if (action == DockAction.controllers) {
      openControllers();
      return;
    }
    if (action == DockAction.settings) {
      openSettings();
      return;
    }
    _toast('Dock action: ${action.name} (not implemented in V1)');
  }

  // --- Gestion des routes Settings / Controllers ----------------------------

  void openControllers() {
    _lastConfirmTime = 0;
    ref.read(overlayProvider.notifier).hide();
    state = ShellMode.controllers;
    _input.rescan();
    _router.go('/controllers');
  }

  void leaveControllers() {
    _lastConfirmTime = 0;
    state = ShellMode.home;
    _router.go('/');
  }

  void openSettings() {
    ref.read(settingsNavProvider.notifier).enter();
    ref.read(overlayProvider.notifier).hide();
    state = ShellMode.settings;
    _input.rescan();
    _router.go('/settings');
  }

  void leaveSettings({bool showOverlay = true}) {
    final nav = ref.read(settingsNavProvider);
    if (nav.learning) _input.cancelLearn();
    ref.read(settingsNavProvider.notifier).setLearning(false);
    state = ShellMode.home;
    _router.go('/');

    // Si une application est en pause à l'arrière-plan, restaurer l'overlay
    if (showOverlay && _controller?.state == LifecycleState.paused) {
      ref.read(overlayProvider.notifier).show(OverlayChoice.resume);
    }
  }

  void _onControllerSignal(ControllerSignal s) {
    switch (s) {
      case ControllerSignal.pausedOverlay:
        if (state == ShellMode.settings) {
          leaveSettings(showOverlay: false);
        } else if (state == ShellMode.controllers) {
          leaveControllers();
        }
        ref.read(overlayProvider.notifier).show(OverlayChoice.resume);
      case ControllerSignal.home:
      case ControllerSignal.error:
        ref.read(overlayProvider.notifier).hide();
      case ControllerSignal.launching:
        break;
    }
  }

  Future<void> _onLearned(Binding learned) {
    if (state == ShellMode.controllers) {
      ref.read(controllersNavigationProvider.notifier).stopGuideLearning();
      _toast('Guide button reassigned.');
      return ref.read(settingsActionsProvider).learnGuide(learned);
    }
    return ref.read(settingsActionsProvider).learned(learned);
  }
}
