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
import 'package:switch_launcher/src/audio/sound_effect.dart';
import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/features/options/application/options_menu_provider.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/session_switch/application/session_switch_provider.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/providers/audio_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/power_providers.dart';
import 'package:switch_launcher/src/providers/sway_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// Modes principaux d'affichage du shell.

/// État du Shell : pilote le mode actuel et coordonne les entrées manette.
final shellControllerProvider = NotifierProvider<ShellController, ShellMode>(
  ShellController.new,
);

class ShellController extends Notifier<ShellMode> {
  AppController? get _controller => ref.read(appControllerProvider);
  InputService get _input => ref.read(inputServiceProvider);
  GoRouter get _router => ref.read(goRouterProvider);

  // Horodatage pour éviter les doubles déclenchements involontaires (debounce bouton A)
  int _lastConfirmTime = 0;
  // Settings opened from the Guide must return to the Guide, while Settings
  // opened from the dock/home returns to the plain home surface.
  bool _settingsFromGuide = false;
  static const int _confirmCooldownMs = 300;

  @override
  ShellMode build() {
    final input = _input;
    final subs = <StreamSubscription<dynamic>>[
      input.onKey.listen(
        _onNav,
        onError: (Object e) => _toast(_strings.labelled('Input error', e)),
      ),
      // Guide is a diagnostic input while the Controllers route is visible;
      // it must not trigger the global lifecycle action behind that page.
      input.onGuide.listen((_) {
        if (ref.read(powerMenuProvider) != null) {
          ref.read(powerMenuProvider.notifier).hide();
          return;
        }
        if (ref.read(optionsMenuProvider) != null) {
          ref.read(optionsMenuProvider.notifier).hide();
          return;
        }
        if (ref.read(sessionSwitchProvider) != null) {
          ref.read(sessionSwitchProvider.notifier).hide();
          return;
        }
        if (state != ShellMode.controllers) _controller?.handleGuide();
      }),
      input.onActivity.listen((_) => _controller?.wakeDisplay()),
      input.onLearned.listen(_onLearned),
      input.onError.listen(_toast),
    ];

    // Only one modal owns the surface at a time, last one opened wins. The
    // Power menu never closes the Guide surface: its `Power` row opens the
    // modal *above* the Guide (`OverlayChoice.power`), so a retained or paused
    // session keeps its overlay while the menu is up.
    ref.listen(overlayProvider, (_, next) {
      if (next != null) {
        ref.read(powerMenuProvider.notifier).hide();
        ref.read(optionsMenuProvider.notifier).hide();
        ref.read(sessionSwitchProvider.notifier).hide();
      }
    });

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

    // Sound preferences are pushed live; the worker keeps running.
    ref.listen(
      settingsProvider.select((s) => (s.soundEffects, s.soundVolume)),
      (_, next) {
        ref.read(soundEffectsProvider)
          ..enabled = next.$1
          ..volume = next.$2;
      },
      fireImmediately: true,
    );

    // Avertissement Sway après initialisation
    final warning = ref.read(swayWarningProvider);
    if (warning != null) {
      scheduleMicrotask(() => _toast(warning));
    }

    return ShellMode.home;
  }

  void _toast(String msg) => ref.read(toastProvider.notifier).show(msg);

  AppStrings get _strings => ref.read(stringsProvider);

  /// Shows an English message, translated when the UI is in French.
  void _say(String english) => _toast(_strings.text(english));

  void _sfx(SoundEffect effect) => ref.read(soundEffectsProvider).play(effect);

  /// Cursor feedback: a tick when it moved, a bump against the end.
  void _move(bool moved) =>
      _sfx(moved ? SoundEffect.move : SoundEffect.boundary);

  void _run(Future<void>? operation) {
    if (operation != null) unawaited(operation);
  }

  // --- Routage des entrées Gamepad (§5.2) ------------------------------------

  void _onNav(NavEvent e) {
    if (!e.isDown) return; // Uniquement sur le front montant (press edge)
    navigate(e.key);
  }

  /// Shared entry point for gamepad events and foreground keyboard shortcuts.
  void navigate(NavKey key) {
    final lifecycle = _controller;
    if (lifecycle?.guideState == GuideSessionState.acquiring ||
        lifecycle?.guideState == GuideSessionState.returning) {
      return;
    }
    // The Power menu is modal over everything else, retained sessions included.
    if (ref.read(powerMenuProvider) != null) {
      _onPowerNav(key);
      return;
    }
    if (ref.read(optionsMenuProvider) != null) {
      _onOptionsNav(key);
      return;
    }
    if (ref.read(sessionSwitchProvider) != null) {
      _onSessionSwitchNav(key);
      return;
    }
    // A retained session leaves the home navigable: its tile leads the row and
    // A on it resumes, while A on another application asks before closing it
    // (`_confirm`). Any other active application is in the foreground and the
    // home view must not react behind it.
    if (state == ShellMode.home && ref.read(overlayProvider) == null) {
      final controller = _controller;
      if (controller?.guideState != GuideSessionState.retained &&
          controller?.state.isActive == true) {
        return;
      }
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
        _move(focus.left());
      case NavKey.right:
        _move(focus.right());
      case NavKey.up:
        _move(focus.up());
      case NavKey.down:
        _move(focus.down());
      case NavKey.l:
      case NavKey.minus:
        _sfx(
          focus.previousSection() ? SoundEffect.section : SoundEffect.boundary,
        );
      case NavKey.r:
      case NavKey.plus:
        _sfx(focus.nextSection() ? SoundEffect.section : SoundEffect.boundary);
      case NavKey.a:
        _throttledConfirm();
      case NavKey.b:
        if (focus.back()) _sfx(SoundEffect.back);
      case NavKey.x:
        _openOptions();
      case NavKey.y:
        _toggleFavourite();
    }
  }

  void _onOverlayNav(NavKey key) {
    final overlay = ref.read(overlayProvider.notifier);
    switch (key) {
      case NavKey.up:
        overlay.move(-1);
        _sfx(SoundEffect.move);
      case NavKey.down:
        overlay.move(1);
        _sfx(SoundEffect.move);
      case NavKey.a:
        _confirmOverlay(ref.read(overlayProvider) ?? OverlayChoice.resume);
      case NavKey.b:
        _sfx(SoundEffect.menuClose);
        _run(_controller?.returnToSession()); // reprise rapide
      default:
        break;
    }
  }

  void _onControllersNav(NavKey key) {
    final nav = ref.read(controllersNavigationProvider.notifier);
    final navigation = ref.read(controllersNavigationProvider);
    switch (key) {
      case NavKey.up:
        _move(nav.up());
      case NavKey.down:
        _move(nav.down());
      case NavKey.a:
        if (ref.read(controllersDevicesProvider).isEmpty) {
          _sfx(SoundEffect.boundary);
          _say('No controllers detected.');
        } else if (navigation.testingDevicePath != null) {
          // A is the primary action in the diagnostic panel.
          _sfx(SoundEffect.select);
          nav.startGuideLearning();
          _input.learnNext();
        } else {
          _sfx(SoundEffect.select);
          nav.startTest();
        }
      case NavKey.b:
        if (navigation.learningGuide) {
          _sfx(SoundEffect.back);
          _input.cancelLearn();
          nav.stopGuideLearning();
        } else if (navigation.testingDevicePath != null) {
          // B is intentionally left available to the raw input diagnostic.
          // Select (minus) is the explicit close action in test mode.
          break;
        } else {
          _sfx(SoundEffect.back);
          leaveControllers();
        }
      case NavKey.minus:
        if (navigation.learningGuide) {
          _sfx(SoundEffect.back);
          _input.cancelLearn();
          nav.stopGuideLearning();
        } else if (navigation.testingDevicePath != null) {
          _sfx(SoundEffect.back);
          nav.stopTest();
        }
      case NavKey.x:
        _sfx(SoundEffect.select);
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
        _sfx(SoundEffect.back);
        _input.cancelLearn();
        notifier.setLearning(false);
      }
      return;
    }

    switch (key) {
      case NavKey.up:
        _move(notifier.up());
      case NavKey.down:
        _move(notifier.down());
      case NavKey.left:
        _move(notifier.backToSidebar());
      case NavKey.right:
        _move(notifier.intoContent());
      case NavKey.l:
      case NavKey.minus:
        _sfx(SoundEffect.section);
        notifier.previousCategory();
      case NavKey.r:
      case NavKey.plus:
        _sfx(SoundEffect.section);
        notifier.nextCategory();
      case NavKey.a:
        if (!nav.onContent) {
          _sfx(
            notifier.intoContent() ? SoundEffect.select : SoundEffect.boundary,
          );
        } else {
          switch (nav.row.action) {
            case final action?:
              _sfx(SoundEffect.select);
              // SettingsActions owns persistence, Moonlight and learning side effects.
              unawaited(ref.read(settingsActionsProvider).execute(action));
            case null:
              _sfx(SoundEffect.boundary);
          }
        }
      case NavKey.b:
        _sfx(SoundEffect.back);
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
        _sfx(SoundEffect.select);
        ref.read(focusProvider.notifier).openSelectedFolder();
        return;
      }
      final entry = focus.selectedEntry;
      if (entry == null) return;
      final ctrl = _controller;
      if (ctrl == null) {
        _sfx(SoundEffect.boundary);
        _say('Cannot launch: Sway IPC unavailable.');
        return;
      }
      // Only one application runs at a time: the retained one resumes, any
      // other asks before the retained one is closed.
      if (ctrl.guideState == GuideSessionState.retained) {
        final running = ctrl.active?.entry;
        if (running == null) {
          _sfx(SoundEffect.boundary);
        } else if (running.id == entry.id) {
          _sfx(SoundEffect.menuClose);
          _run(ctrl.returnToSession());
        } else {
          _sfx(SoundEffect.menuOpen);
          ref
              .read(sessionSwitchProvider.notifier)
              .show(running: running, target: entry);
        }
        return;
      }
      _sfx(SoundEffect.launch);
      ctrl.launch(entry);
    } else {
      _sfx(SoundEffect.select);
      _onDockAction(focus.selectedDock);
    }
  }

  void _confirmOverlay(OverlayChoice choice) {
    switch (choice) {
      case OverlayChoice.resume:
        _sfx(SoundEffect.menuClose);
        _run(_controller?.returnToSession());
      case OverlayChoice.power:
        // The same modal as the dock's Power button, drawn above the Guide
        // surface. The Guide keeps `power` as its selection, so B closes the
        // modal and comes back to the exact same row.
        _sfx(SoundEffect.menuOpen);
        ref.read(powerMenuProvider.notifier).show();
      case OverlayChoice.home:
        _sfx(SoundEffect.select);
        _run(_controller?.retainSessionAtLauncher());
      case OverlayChoice.quit:
        _sfx(SoundEffect.select);
        _run(_controller?.closeActive());
      case OverlayChoice.settings:
        _sfx(SoundEffect.select);
        openSettings(fromGuide: true);
    }
  }

  void _onDockAction(DockAction action) {
    switch (action) {
      case DockAction.controllers:
        openControllers();
      case DockAction.settings:
        openSettings();
      case DockAction.power:
        _sfx(SoundEffect.menuOpen);
        ref.read(powerMenuProvider.notifier).show();
    }
  }

  // --- Menu Options (§5.2) --------------------------------------------------

  /// X on a tile opens the Options menu. Folders have no options yet, so the
  /// key only bumps against the boundary there.
  void _openOptions() {
    final focus = ref.read(focusProvider);
    final node = focus.selectedNode;
    if (focus.region != FocusRegion.tiles || node is! CatalogApplication) {
      _sfx(SoundEffect.boundary);
      return;
    }
    // Closing is only meaningful for the application that is actually running,
    // possibly kept on the home screen as a retained session.
    final runningId = _controller?.snapshot.applicationId ?? '';
    _sfx(SoundEffect.menuOpen);
    ref
        .read(optionsMenuProvider.notifier)
        .show(node, canClose: runningId.isNotEmpty && runningId == node.id);
  }

  // --- Favoris (§5.2) -------------------------------------------------------

  /// Y pins the selected tile into the favourites row, or unpins it. Folders
  /// and the dock have nothing to pin, so the key bumps there.
  void _toggleFavourite() {
    final focus = ref.read(focusProvider);
    final node = focus.selectedNode;
    if (focus.region != FocusRegion.tiles || node is! CatalogApplication) {
      _sfx(SoundEffect.boundary);
      return;
    }
    _sfx(SoundEffect.select);
    _run(ref.read(settingsActionsProvider).toggleFavorite(node.id));
  }

  void _onOptionsNav(NavKey key) {
    final menu = ref.read(optionsMenuProvider.notifier);
    final state = ref.read(optionsMenuProvider);
    if (state == null) return;

    if (state.detailsVisible) {
      // Read-only panel: either face button returns to the row list.
      if (key == NavKey.a || key == NavKey.b) {
        _sfx(SoundEffect.back);
        menu.back();
      }
      return;
    }

    switch (key) {
      case NavKey.up:
        menu.move(-1);
        _sfx(SoundEffect.move);
      case NavKey.down:
        menu.move(1);
        _sfx(SoundEffect.move);
      case NavKey.a:
        _run(_runOptionsRow(state.selected));
      case NavKey.b:
        _sfx(SoundEffect.menuClose);
        menu.hide();
      default:
        break;
    }
  }

  Future<void> _runOptionsRow(OptionsRow row) async {
    final state = ref.read(optionsMenuProvider);
    if (state == null) return;
    final menu = ref.read(optionsMenuProvider.notifier);
    switch (row) {
      case OptionsRow.details:
        _sfx(SoundEffect.select);
        menu.showDetails();
      case OptionsRow.remove:
        _sfx(SoundEffect.select);
        menu.hide();
        await ref.read(settingsActionsProvider).removeFromList(state.node.id);
      case OptionsRow.close:
        _sfx(SoundEffect.menuClose);
        menu.hide();
        await _controller?.closeActive();
    }
  }

  // --- Fermer la session conservée -----------------------------------------

  void _onSessionSwitchNav(NavKey key) {
    final prompt = ref.read(sessionSwitchProvider);
    if (prompt == null) return;
    final notifier = ref.read(sessionSwitchProvider.notifier);
    switch (key) {
      case NavKey.up:
        notifier.move(-1);
        _sfx(SoundEffect.move);
      case NavKey.down:
        notifier.move(1);
        _sfx(SoundEffect.move);
      case NavKey.a:
        notifier.hide();
        switch (prompt.selected) {
          case SessionSwitchChoice.cancel:
            _sfx(SoundEffect.menuClose);
          case SessionSwitchChoice.close:
            _run(_switchSession(prompt.target));
        }
      case NavKey.b:
        _sfx(SoundEffect.menuClose);
        notifier.hide();
      default:
        break;
    }
  }

  /// Closes the retained session, then starts [target]. A close that did not
  /// go through (busy lifecycle, failed teardown) leaves the session in place
  /// and says so rather than starting nothing silently.
  Future<void> _switchSession(CatalogApplication target) async {
    final ctrl = _controller;
    if (ctrl == null) return;
    _sfx(SoundEffect.select);
    await ctrl.closeActive();
    if (ctrl.hasActive) {
      _say('The running software could not be closed.');
      return;
    }
    _sfx(SoundEffect.launch);
    await ctrl.launch(target);
  }

  // --- Menu Power (§5.1) ----------------------------------------------------

  void _onPowerNav(NavKey key) {
    final menu = ref.read(powerMenuProvider.notifier);
    switch (key) {
      case NavKey.up:
        menu.move(-1);
        _sfx(SoundEffect.move);
      case NavKey.down:
        menu.move(1);
        _sfx(SoundEffect.move);
      case NavKey.a:
        _run(_runPower());
      case NavKey.b:
        _sfx(SoundEffect.back);
        menu.hide();
      default:
        break;
    }
  }

  Future<void> _runPower() async {
    final action = ref.read(powerMenuProvider);
    if (action == null) return;
    ref.read(powerMenuProvider.notifier).hide();
    _sfx(SoundEffect.select);
    try {
      await ref.read(powerPortProvider).execute(action);
    } catch (error) {
      _toast(_strings.labelled('Could not run the power action', error));
    }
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

  void openSettings({bool fromGuide = false}) {
    _settingsFromGuide = fromGuide;
    ref.read(settingsNavProvider.notifier).enter();
    ref.read(overlayProvider.notifier).hide();
    state = ShellMode.settings;
    _input.rescan();
    _router.go('/settings');
  }

  void leaveSettings({bool showOverlay = true}) {
    final nav = ref.read(settingsNavProvider);
    final fromGuide = _settingsFromGuide;
    _settingsFromGuide = false;
    if (nav.learning) _input.cancelLearn();
    ref.read(settingsNavProvider.notifier).setLearning(false);
    state = ShellMode.home;
    _router.go('/');

    // Si une application est en pause à l'arrière-plan, restaurer l'overlay
    if (showOverlay && fromGuide && _controller?.guideSessionActive == true) {
      ref.read(overlayProvider.notifier).show(OverlayChoice.resume);
    }
  }

  void _onControllerSignal(ControllerSignal s) {
    // A structural signal dismisses the modals: Power, tile Options and the
    // close-session prompt.
    ref.read(powerMenuProvider.notifier).hide();
    ref.read(optionsMenuProvider.notifier).hide();
    ref.read(sessionSwitchProvider.notifier).hide();
    switch (s) {
      case ControllerSignal.pausedOverlay:
      case ControllerSignal.guideMenu:
        _sfx(SoundEffect.menuOpen);
        if (state == ShellMode.settings) {
          leaveSettings(showOverlay: false);
        } else if (state == ShellMode.controllers) {
          leaveControllers();
        }
        ref.read(overlayProvider.notifier).show(OverlayChoice.resume);
      case ControllerSignal.home:
      case ControllerSignal.error:
        if (state == ShellMode.settings) {
          leaveSettings(showOverlay: false);
        } else if (state == ShellMode.controllers) {
          leaveControllers();
        }
        ref.read(overlayProvider.notifier).hide();
      case ControllerSignal.launching:
        break;
    }
  }

  Future<void> _onLearned(Binding learned) {
    if (state == ShellMode.controllers) {
      ref.read(controllersNavigationProvider.notifier).stopGuideLearning();
      _say('Guide button reassigned.');
      return ref.read(settingsActionsProvider).learnGuide(learned);
    }
    return ref.read(settingsActionsProvider).learned(learned);
  }
}
