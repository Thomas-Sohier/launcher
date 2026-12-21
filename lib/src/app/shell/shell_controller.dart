// Shell orchestration layer — the input router + mode coordinator.
//
// It wires input/controller streams to intents and decides which surface owns
// a key: the modal in the shared slot, then the Guide menu, then the current
// route. Each surface turns its keys into intents in `input/`. Its own state is
// a single enum — which route is shown. Everything else lives in the focused
// notifiers the surfaces drive.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/router.dart';
import 'package:switch_launcher/src/app/shell/input/home_input.dart';
import 'package:switch_launcher/src/app/shell/input/key_repeater.dart';
import 'package:switch_launcher/src/app/shell/input/modal_input.dart';
import 'package:switch_launcher/src/app/shell/input/overlay_input.dart';
import 'package:switch_launcher/src/app/shell/input/page_input.dart';
import 'package:switch_launcher/src/app/shell/input/power_button.dart';
import 'package:switch_launcher/src/app/shell/input/quick_menu_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/application/launch_profile_latch.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/close_game_state.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/features/power/models/power_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/switch_game_state.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/audio_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';

/// État du Shell : pilote le mode actuel et coordonne les entrées manette.
final shellControllerProvider = NotifierProvider<ShellController, ShellMode>(
  ShellController.new,
);

class ShellController extends Notifier<ShellMode> implements ShellRoutes {
  GoRouter get _router => ref.read(goRouterProvider);

  late final ShellInput _feedback;
  late final HomeInput _home;
  late final OverlayInput _overlay;
  late final SettingsInput _settings;
  late final ControllersInput _controllers;
  late final PowerMenuInput _power;
  late final OptionsMenuInput _options;
  late final SessionSwitchInput _sessionSwitch;
  late final QuickMenuInput _quickMenu;
  late final SwitchGameInput _switchGame;
  late final CloseGameInput _closeGame;
  late final KeyRepeater _repeater;
  late final PowerButton _powerButton;

  @override
  ShellMode build() {
    _feedback = ShellInput(ref);
    _home = HomeInput(ref, this);
    _settings = SettingsInput(ref, this);
    _controllers = ControllersInput(ref, this);
    _power = PowerMenuInput(ref);
    _options = OptionsMenuInput(ref);
    _sessionSwitch = SessionSwitchInput(ref);
    _quickMenu = QuickMenuInput(ref);
    _overlay = OverlayInput(ref, _quickMenu);
    _switchGame = SwitchGameInput(ref);
    _closeGame = CloseGameInput(ref);
    _repeater = KeyRepeater(onRepeat: navigate, surface: _repeatSurface);
    ref.onDispose(_repeater.cancel);
    _powerButton = PowerButton(onPress: _sleepFromPowerButton);

    final input = _feedback.input;
    final subs = <StreamSubscription<dynamic>>[
      input.onKey.listen(
        _onNav,
        onError: (Object e) =>
            _feedback.error(_feedback.strings.labelled('Input error', e)),
      ),
      // Guide is a diagnostic input while the Controllers route is visible;
      // it must not trigger the global lifecycle action behind that page.
      input.onGuide.listen((_) {
        Log.guide.info(
          'Guide event (mode=${state.name}, modal=${ref.read(modalProvider)?.runtimeType}, '
          'lifecycle=${_lifecycle == null ? 'none' : _lifecycle!.state.name})',
        );
        final modal = ref.read(modalProvider);
        // Over a running game, Guide goes from the quick menu straight to the
        // Guide menu: the lifecycle takes the window and the input over.
        if (modal is QuickMenuState && _lifecycle?.quickMenuOpen == true) {
          _modal.hide();
          _lifecycle?.handleGuide();
          return;
        }
        if (modal != null) {
          _dismissModal();
          return;
        }
        if (state != ShellMode.controllers) _lifecycle?.handleGuide();
      }),
      input.onActivity.listen((_) {
        _lifecycle?.wakeDisplay();
        ref.read(screenIdlePortProvider).reportActivity();
      }),
      input.onLearned.listen(_onLearned),
      input.onError.listen((message) {
        Log.input.warning('input error: $message');
        _feedback.toast(message);
      }),
    ];

    // The Guide surface replaces whichever modal was up on the home. Its own
    // modals are opened while it keeps its selection, so they survive.
    ref.listen(overlayProvider, (_, next) {
      if (next != null) _modal.hide();
    });

    final ctrl = _lifecycle;
    if (ctrl != null) {
      final history = ref.read(launchHistoryProvider.notifier);
      subs
        ..add(ctrl.onSignal.listen(_onControllerSignal))
        // Typed launch failures arrive as fixed English sentences.
        ..add(
          ctrl.onError.listen(
            (m) => _feedback.say(
              _feedback.strings.lifecycleError(m),
              severity: ToastSeverity.error,
            ),
          ),
        )
        // Orders the home rows by last launch.
        ..add(ctrl.onState.listen((_) => history.observe(ctrl.snapshot)))
        // Applies the game's performance profile while it runs.
        ..add(ctrl.onState.listen((_) => _applyPerfProfile(ctrl.snapshot)))
        // Opens the game profile asked for during the launch.
        ..add(ctrl.onState.listen((_) => _followProfileLatch(ctrl.snapshot)));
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
    final warning = ref.read(compositorWarningProvider);
    if (warning != null) {
      scheduleMicrotask(() => _feedback.error(warning));
    }

    return ShellMode.home;
  }

  AppController? get _lifecycle => _feedback.lifecycle;
  InputService get _input => _feedback.input;
  ModalNotifier get _modal => _feedback.modal;

  // --- Routage des entrées Gamepad (§5.2) ------------------------------------

  void _onNav(NavEvent e) {
    // The power button sleeps the machine from any surface, even in a game.
    if (e.key == NavKey.power) {
      _powerButton.handle(e);
      return;
    }
    if (e.isDown) navigate(e.key); // Press edge only
    // A held direction repeats in the launcher, never towards a game.
    _repeater.handle(e);
  }

  /// Press of the power button: sleep, as on a console.
  void _sleepFromPowerButton() {
    Log.app.info('power button: sleep');
    _feedback.run(_feedback.sleep());
  }

  /// Token of the surface a repeated direction would act on; null when the
  /// launcher must stay still (transition, application in the foreground).
  Object? _repeatSurface() {
    final lifecycle = _lifecycle;
    final overlay = ref.read(overlayProvider);
    if (_isLifecycleTransitioning(lifecycle) ||
        _isHomeBlockedByActiveApp(lifecycle, overlay)) {
      return null;
    }
    return (state, ref.read(modalProvider)?.runtimeType, overlay != null);
  }

  bool _isLifecycleTransitioning(AppController? lifecycle) =>
      lifecycle?.guideState == GuideSessionState.acquiring ||
      lifecycle?.guideState == GuideSessionState.returning;

  /// An active application (not a retained session) owns the screen: the home
  /// view must not react behind it.
  bool _isHomeBlockedByActiveApp(AppController? lifecycle, Object? overlay) =>
      state == ShellMode.home &&
      overlay == null &&
      lifecycle?.guideState != GuideSessionState.retained &&
      lifecycle?.state.isActive == true;

  void _dismissModal() {
    if (ref.read(modalProvider) is QuickMenuState) {
      unawaited(_quickMenu.close());
    } else {
      _modal.hide();
    }
  }

  /// Shared entry point for gamepad events and foreground keyboard shortcuts.
  void navigate(NavKey key) {
    // Volume keys work everywhere, above a running application too.
    if (key == NavKey.volumeUp || key == NavKey.volumeDown) {
      _quickMenu.stepVolume(key == NavKey.volumeUp ? 1 : -1);
      return;
    }
    final lifecycle = _lifecycle;
    if (_isLifecycleTransitioning(lifecycle)) {
      return;
    }
    // A modal is above everything else, retained sessions included.
    if (key == NavKey.quickMenu) {
      Log.quickMenu.info(
        'quick menu button (mode=${state.name}, '
        'guide=${lifecycle?.guideState.name}, modal=${ref.read(modalProvider)?.runtimeType})',
      );
    }
    if (key == NavKey.quickMenu && state == ShellMode.home) {
      final guide = lifecycle?.guideState ?? GuideSessionState.closed;
      if (ref.read(overlayProvider) != null ||
          guide != GuideSessionState.open) {
        _quickMenu.toggle();
      } else if (ref.read(modalProvider) is QuickMenuState) {
        _quickMenu.toggle();
      }
      return;
    }
    switch (ref.read(modalProvider)) {
      case final QuickMenuState menu:
        return _quickMenu.handle(key, menu);
      case final PowerMenuState menu:
        return _power.handle(key, menu);
      case final PowerConfirmState confirm:
        return _power.handleConfirm(key, confirm);
      case final OptionsMenuState menu:
        return _options.handle(key, menu);
      case final SessionSwitchState prompt:
        return _sessionSwitch.handle(key, prompt);
      case final SwitchGameState list:
        return _switchGame.handle(key, list);
      case final CloseGameState prompt:
        return _closeGame.handle(key, prompt);
      case _:
        break;
    }
    final overlay = ref.read(overlayProvider);
    // B gives up a start that takes too long: SIGTERM to the group, then
    // SIGKILL after `close_timeout_ms`.
    // B during a Steam start (no process followed yet) gives up waiting.
    if (key == NavKey.b && lifecycle?.hasPendingLaunch == true) {
      _feedback.sfx(SoundEffect.back);
      lifecycle!.cancelPendingLaunch();
      return;
    }
    if (key == NavKey.b && lifecycle?.state == LifecycleState.starting) {
      _feedback.sfx(SoundEffect.back);
      _feedback.run(lifecycle!.closeActive());
      return;
    }
    // Y while a game starts asks for its profile once it runs. Only before it
    // runs: afterwards the button belongs to the game.
    if (key == NavKey.y &&
        state == ShellMode.home &&
        lifecycle != null &&
        (lifecycle.hasPendingLaunch ||
            lifecycle.state == LifecycleState.starting)) {
      final latch = ref.read(launchProfileLatchProvider.notifier);
      if (latch.request(lifecycle.snapshot.applicationId)) {
        _feedback.sfx(SoundEffect.select);
      }
      return;
    }
    // A retained session leaves the home navigable: its tile leads the row and
    // A on it resumes, while A on another application asks before closing it.
    // Any other active application is in the foreground and the home view
    // must not react behind it.
    if (_isHomeBlockedByActiveApp(lifecycle, overlay)) {
      return;
    }
    // Hiérarchie modale stricte
    switch (state) {
      case ShellMode.settings:
        _settings.handle(key);
      case ShellMode.controllers:
        _controllers.handle(key);
      case ShellMode.home when overlay != null:
        _overlay.handle(key, overlay);
      case ShellMode.home:
        _home.handle(key);
    }
  }

  // --- Tactile -------------------------------------------------------------

  /// Touch screen and pointer (`shared/touch/`). A drawn button is its key; an
  /// item is selected by a first tap, and a tap on the selection is A, as on
  /// the console. Same gates as [navigate]: the surface that would own a key
  /// owns the touch.
  void touch(TouchTarget target) {
    switch (target) {
      case TouchKey(:final key):
        navigate(key);
      case final TouchItem item:
        switch (_select(item)) {
          case true:
            _feedback.sfx(SoundEffect.move);
          case false:
            navigate(NavKey.a);
          case null:
            break;
        }
    }
  }

  /// True: the selection moved to [item]. False: [item] already was the
  /// selection. Null: nothing on screen owns it (stale frame, busy surface).
  bool? _select(TouchItem item) {
    final lifecycle = _lifecycle;
    if (_isLifecycleTransitioning(lifecycle)) {
      return null;
    }
    final value = item.value;
    final modal = ref.read(modalProvider);
    if (modal != null) {
      if (item.area != TouchArea.choice) return null;
      if (value is QuickSegment) {
        _quickMenu.selectProfile(value.profile);
        return null;
      }
      final LauncherModal? next = switch ((modal, value)) {
        (final QuickMenuState m, final QuickRow row) => m.at(row),
        (PowerMenuState(), final PowerAction action) => PowerMenuState(action),
        (final PowerConfirmState c, final PowerConfirmChoice choice) =>
          PowerConfirmState(c.action, selected: choice),
        (final OptionsMenuState m, final OptionsRow row)
            when !m.detailsVisible && m.rows.contains(row) =>
          m.copyWith(selected: row),
        (final SessionSwitchState s, final SessionSwitchChoice choice) =>
          s.copyWith(selected: choice),
        (final SwitchGameState s, final int index)
            when index < s.candidates.length =>
          s.at(index),
        (CloseGameState(), final CloseGameChoice choice) => CloseGameState(
          choice,
        ),
        _ => null,
      };
      if (next == null) return null;
      if (next == modal) return false;
      ref.read(modalProvider.notifier).show(next);
      return true;
    }
    final overlay = ref.read(overlayProvider);
    if (state == ShellMode.home && overlay != null) {
      if (value is! OverlayChoice) return null;
      if (value == overlay) return false;
      ref.read(overlayProvider.notifier).show(value);
      return true;
    }
    if (_isHomeBlockedByActiveApp(lifecycle, null)) {
      return null;
    }
    if (value is! int) return null;
    switch ((state, item.area)) {
      case (ShellMode.home, TouchArea.tile):
        final focus = ref.read(focusProvider);
        if (focus.isTilesRegion && focus.tileIndex == value) return false;
        return ref.read(focusProvider.notifier).selectTile(value) ? true : null;
      case (ShellMode.home, TouchArea.dock):
        final focus = ref.read(focusProvider);
        if (focus.isDockRegion && focus.dockIndex == value) return false;
        return ref.read(focusProvider.notifier).selectDock(value) ? true : null;
      case (ShellMode.settings, TouchArea.settingsCategory):
        final nav = ref.read(settingsNavProvider);
        if (!nav.onContent && nav.categoryIndex == value) return false;
        return ref.read(settingsNavProvider.notifier).selectCategory(value)
            ? true
            : null;
      case (ShellMode.settings, TouchArea.settingsRow):
        final nav = ref.read(settingsNavProvider);
        if (nav.onContent && nav.rowIndex == value) return false;
        return ref.read(settingsNavProvider.notifier).selectRow(value)
            ? true
            : null;
      default:
        return null;
    }
  }

  // --- Gestion des routes Settings / Controllers ----------------------------

  @override
  void openControllers() {
    _home.resetConfirm();
    ref.read(overlayProvider.notifier).hide();
    Log.app.info('route: controllers');
    state = ShellMode.controllers;
    _input.rescan();
    _router.go('/controllers');
  }

  @override
  void leaveControllers() {
    _home.resetConfirm();
    state = ShellMode.home;
    _router.go('/');
  }

  @override
  void openSettings() {
    ref.read(settingsNavProvider.notifier).enter();
    ref.read(filePanelProvider.notifier).hide();
    ref.read(overlayProvider.notifier).hide();
    Log.app.info('route: settings');
    state = ShellMode.settings;
    _input.rescan();
    _router.go('/settings');
  }

  @override
  void leaveSettings() {
    final nav = ref.read(settingsNavProvider);
    if (nav.learning) _input.cancelLearn();
    ref.read(settingsNavProvider.notifier).setLearning(false);
    ref.read(filePanelProvider.notifier).hide();
    state = ShellMode.home;
    _router.go('/');
  }

  void _onControllerSignal(ControllerSignal s) {
    Log.lifecycle.fine('controller signal: ${s.name}');
    // A structural signal dismisses the modal: Power, tile Options or the
    // close-session prompt.
    _modal.hide();
    switch (s) {
      case ControllerSignal.pausedOverlay:
      case ControllerSignal.guideMenu:
        _feedback.sfx(SoundEffect.menuOpen);
        _leavePage();
        ref.read(overlayProvider.notifier).show(OverlayChoice.resume);
      case ControllerSignal.home:
      case ControllerSignal.error:
        // `home` also ends a return to the game, which keeps its profile.
        if (!_applicationOnScreen) {
          unawaited(ref.read(perfProfileApplierProvider).restore());
        }
        _leavePage();
        ref.read(overlayProvider.notifier).hide();
      case ControllerSignal.launching:
        break;
    }
  }

  bool get _applicationOnScreen {
    final ctrl = _lifecycle;
    return ctrl != null &&
        ctrl.hasActive &&
        ctrl.guideState != GuideSessionState.retained;
  }

  /// `running`/`resuming` apply the game's profile; the end of the session
  /// or the way back to the home restores the global one. Best effort.
  void _applyPerfProfile(LifecycleSnapshot snapshot) {
    final applier = ref.read(perfProfileApplierProvider);
    if (snapshot.state.isTerminal) {
      unawaited(applier.restore());
    } else if (_lifecycle?.guideState != GuideSessionState.retained &&
        (snapshot.state == LifecycleState.running ||
            snapshot.state == LifecycleState.resuming)) {
      unawaited(applier.apply(snapshot.applicationId));
    }
  }

  /// Keeps the latched request while its game is starting, honours it once it
  /// runs, and drops it when the launch ends any other way.
  void _followProfileLatch(LifecycleSnapshot snapshot) {
    final latched = ref.read(launchProfileLatchProvider);
    if (latched == null) return;
    final same = snapshot.applicationId == latched;
    final starting =
        snapshot.state == LifecycleState.starting ||
        (snapshot.state == LifecycleState.stopped && snapshot.launching);
    if (same && starting) return;
    ref.read(launchProfileLatchProvider.notifier).drop();
    if (same && snapshot.state == LifecycleState.running) {
      _quickMenu.openOnProfile();
    }
  }

  /// Back to the home route: the signal decides about the Guide.
  void _leavePage() {
    switch (state) {
      case ShellMode.settings:
        leaveSettings();
      case ShellMode.controllers:
        leaveControllers();
      case ShellMode.home:
        break;
    }
  }

  Future<void> _onLearned(Binding learned) {
    if (state == ShellMode.controllers) {
      ref.read(controllersNavigationProvider.notifier).stopGuideLearning();
      return ref.read(settingsActionsProvider).learnGuide(learned);
    }
    return ref.read(settingsActionsProvider).learned(learned);
  }
}
