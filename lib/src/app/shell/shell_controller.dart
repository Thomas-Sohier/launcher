// Shell orchestration layer — the input router + mode coordinator.
//
// It wires input/controller streams to intents and decides which surface owns
// a key: the modal in the shared slot, then the Guide menu, then the current
// route. Each surface turns its keys into intents in `input/`. Its own state is
// a single enum — which route is shown. Everything else lives in the focused
// notifiers the surfaces drive.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/app/router.dart';
import 'package:switch_launcher/src/app/shell/input/game_config_input.dart';
import 'package:switch_launcher/src/app/shell/input/home_input.dart';
import 'package:switch_launcher/src/app/shell/input/key_repeater.dart';
import 'package:switch_launcher/src/app/shell/input/modal_input.dart';
import 'package:switch_launcher/src/app/shell/input/overlay_input.dart';
import 'package:switch_launcher/src/app/shell/input/page_input.dart';
import 'package:switch_launcher/src/app/shell/input/power_button.dart';
import 'package:switch_launcher/src/app/shell/input/quick_menu_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/app/shell/input/text_entry_input.dart';
import 'package:switch_launcher/src/app/shell/input/touch_router.dart';
import 'package:switch_launcher/src/app/shell/session_follower.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/home/application/launch_profile_latch.dart';
import 'package:switch_launcher/src/features/idle/application/screen_blanker.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/close_game_state.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/features/power/models/power_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/switch_game_state.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/remove_confirm_state.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_controller_port.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/audio_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/feedback_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/providers/screenshot_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// The single surface that currently owns non-volume navigation input.
sealed class ActiveInputSurface {
  const ActiveInputSurface();
}

/// The Guide layer is acquiring or returning input; navigation is ignored.
final class TransitioningSurface extends ActiveInputSurface {
  const TransitioningSurface();
}

/// The virtual keyboard owns every non-volume key.
final class TextEntrySurface extends ActiveInputSurface {
  const TextEntrySurface(this.session);

  final int session;
}

/// A modal in the shared slot owns keys above routes and active apps.
final class ModalSurface extends ActiveInputSurface {
  const ModalSurface(this.modal);

  final Object modal;
}

/// A launch waiting for its process (Steam client starting).
final class PendingLaunchSurface extends ActiveInputSurface {
  const PendingLaunchSurface();
}

/// A followed process whose window has not appeared yet.
final class StartingLaunchSurface extends ActiveInputSurface {
  const StartingLaunchSurface();
}

/// An active (non-retained) application owns the screen behind the home view.
final class BlockedByAppSurface extends ActiveInputSurface {
  const BlockedByAppSurface();
}

/// The Guide overlay is open on the home route.
final class GuideOverlaySurface extends ActiveInputSurface {
  const GuideOverlaySurface(this.choice);

  final OverlayChoice choice;
}

/// A regular route (`home`, `settings`, `controllers`).
final class RouteSurface extends ActiveInputSurface {
  const RouteSurface(this.mode);

  final ShellMode mode;
}

/// Resolves which surface receives navigation input, in strict priority order.
ActiveInputSurface resolveInputSurface({
  required ShellMode mode,
  required LifecycleControllerPort? lifecycle,
  required int? textEntrySession,
  required Object? modal,
  required OverlayChoice? overlay,
}) {
  final guideState = lifecycle?.guideState;
  if (guideState == GuideSessionState.acquiring ||
      guideState == GuideSessionState.returning) {
    return const TransitioningSurface();
  }
  if (textEntrySession != null) {
    return TextEntrySurface(textEntrySession);
  }
  if (modal != null) {
    return ModalSurface(modal);
  }
  if (lifecycle?.hasPendingLaunch == true) {
    return const PendingLaunchSurface();
  }
  if (lifecycle?.state == LifecycleState.starting) {
    return const StartingLaunchSurface();
  }
  if (mode == ShellMode.home &&
      overlay == null &&
      guideState != GuideSessionState.retained &&
      lifecycle?.state.isActive == true) {
    return const BlockedByAppSurface();
  }
  if (mode == ShellMode.home && overlay != null) {
    return GuideOverlaySurface(overlay);
  }
  return RouteSurface(mode);
}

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
  late final GameConfigInput _gameConfig;
  late final PowerMenuInput _power;
  late final OptionsMenuInput _options;
  late final SessionSwitchInput _sessionSwitch;
  late final QuickMenuInput _quickMenu;
  late final SwitchGameInput _switchGame;
  late final CloseGameInput _closeGame;
  late final RemoveConfirmInput _removeConfirm;
  late final TextEntryInput _textEntry;
  late final KeyRepeater _repeater;
  late final KeyRepeater _volumeRepeater;
  late final PowerButton _powerButton;
  late final TouchRouter _touch;
  late ScreenBlanker _blanker;

  @override
  ShellMode build() {
    _feedback = ShellInput(ref);
    _home = HomeInput(ref, this);
    _settings = SettingsInput(ref, this);
    _controllers = ControllersInput(ref, this);
    _gameConfig = GameConfigInput(ref, this);
    _power = PowerMenuInput(ref);
    _options = OptionsMenuInput(ref, this);
    _sessionSwitch = SessionSwitchInput(ref);
    _quickMenu = QuickMenuInput(ref);
    _overlay = OverlayInput(ref, _quickMenu);
    _switchGame = SwitchGameInput(ref);
    _closeGame = CloseGameInput(ref);
    _removeConfirm = RemoveConfirmInput(ref);
    _textEntry = TextEntryInput(ref);
    _touch = TouchRouter(
      ref,
      navigate: navigate,
      mode: () => state,
      isTransitioning: _isLifecycleTransitioning,
      isHomeBlocked: _isHomeBlockedByActiveApp,
      quickMenu: _quickMenu,
      textEntry: _textEntry,
      onSelectGameConfigMode: _gameConfig.selectPerformanceMode,
    );
    _repeater = KeyRepeater(
      onRepeat: navigate,
      surface: _repeatSurface,
      repeats: (key) => ref.read(textEntryProvider) == null
          ? KeyRepeater.repeatable.contains(key)
          : TextEntryInput.repeatable.contains(key),
    );
    _volumeRepeater = KeyRepeater(
      onRepeat: navigate,
      surface: () => _volumeRepeatSurface,
      repeats: (key) => key == NavKey.volumeUp || key == NavKey.volumeDown,
      initialDelay: const Duration(milliseconds: 350),
      interval: const Duration(milliseconds: 100),
    );
    ref.onDispose(_repeater.cancel);
    ref.onDispose(_volumeRepeater.cancel);
    _powerButton = PowerButton(onPress: _sleepFromPowerButton);

    _blanker = ref.watch(screenBlankerProvider);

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
        if (_blanker.press(#guide)) return;
        Log.guide.info(
          'Guide event (mode=${state.name}, modal=${ref.read(modalProvider)?.runtimeType}, '
          'lifecycle=${_lifecycle == null ? 'none' : _lifecycle!.state.name})',
        );
        // Over a running game, Guide goes from the quick menu straight to the
        // Guide menu: the lifecycle takes the window and the input over.
        switch (_activeSurface()) {
          case ModalSurface(modal: QuickMenuState())
              when _lifecycle?.quickMenuOpen == true:
            _modal.hide();
            _lifecycle?.handleGuide();
          case ModalSurface():
            _dismissModal();
          case TextEntrySurface() when ref.read(modalProvider) != null:
            _dismissModal();
          case _:
            if (state != ShellMode.controllers) _lifecycle?.handleGuide();
        }
      }),
      input.onActivity.listen((_) {
        _lifecycle?.wakeDisplay();
        ref.read(screenIdlePortProvider).reportActivity();
        _blanker.activity();
      }),
      input.onLearned.listen(_onLearned),
      input.onError.listen((message) {
        if (shouldToastInputError(message)) {
          Log.input.warning('input error: $message');
          _feedback.toast(_feedback.strings.text(message));
        } else {
          Log.input.fine('input error (transient): $message');
        }
      }),
    ];

    // Puts the player's touchpad, gyroscope, brightness and volume choices back
    // for the session.
    ref
      ..read(padSensorsKeeperProvider)
      ..read(quickLevelsKeeperProvider);

    // The Guide surface replaces whichever modal was up on the home. Its own
    // modals are opened while it keeps its selection, so they survive.
    ref.listen(overlayProvider, (_, next) {
      if (next != null) _modal.hide();
    });

    final ctrl = _lifecycle;
    if (ctrl != null) {
      final session = SessionFollower(ref, _quickMenu);
      subs
        ..add(ctrl.onSignal.listen(_onControllerSignal))
        ..add(
          ctrl.onError.listen(
            (e) => _feedback.say(
              _feedback.strings.lifecycleError(e),
              severity: e.isFailure ? ToastSeverity.error : ToastSeverity.info,
            ),
          ),
        )
        ..addAll(session.follow(ctrl));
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
    } else if (ref.read(configProvider.notifier).startupError
        case final error?) {
      scheduleMicrotask(
        () => _feedback.error(
          _feedback.strings.labelled(
            'Invalid configuration, defaults used',
            '$error'.split('\n').first,
          ),
        ),
      );
    }

    // Restore saved global performance profile (CPU boost, SMT, CPU cores,
    // EPP…) and apply transient home power-save on startup when no game is
    // active. Both share PerfProfileApplier's serial queue.
    if (!_applicationOnScreen) {
      scheduleMicrotask(() {
        if (!ref.mounted) return;
        final applier = ref.read(perfProfileApplierProvider);
        unawaited(applier.applyGlobalOnStartup());
        unawaited(applier.enterHome());
      });
    }

    return ShellMode.home;
  }

  LifecycleControllerPort? get _lifecycle => _feedback.lifecycle;
  InputService get _input => _feedback.input;
  ModalNotifier get _modal => _feedback.modal;

  // --- Routage des entrées Gamepad (§5.2) ------------------------------------

  void _onNav(NavEvent e) {
    // The press that wakes a blanked screen does nothing else.
    if (e.isDown ? _blanker.press(e.key) : _blanker.release(e.key)) return;
    // The power button sleeps the machine from any surface, even in a game.
    if (e.key == NavKey.power) {
      _powerButton.handle(e);
      return;
    }
    // Held volume buttons repeat everywhere, including over a running game.
    if (e.key == NavKey.volumeUp || e.key == NavKey.volumeDown) {
      if (e.isDown) navigate(e.key);
      _volumeRepeater.handle(e);
      return;
    }
    if (e.isDown) navigate(e.key); // Press edge only
    // A held direction repeats in the launcher, never towards a game.
    _repeater.handle(e);
  }

  /// A hardware keyboard event, before it is read as navigation; true: it
  /// only woke the screen. [key] is null for a key without a mapping.
  bool wakeKey(NavKey? key, KeyEvent event) {
    final id = key ?? event.physicalKey;
    return switch (event) {
      KeyDownEvent() => _blanker.press(id),
      KeyUpEvent() => _blanker.release(id),
      _ => _blanker.repeat(id),
    };
  }

  /// A hardware keyboard event while the virtual keyboard is open, which
  /// types into it; false: the usual handling applies.
  bool typeKey(KeyEvent event) =>
      ref.read(textEntryProvider) != null && _textEntry.handleKey(event);

  /// Press of the power button: sleep, as on a console.
  void _sleepFromPowerButton() {
    Log.app.info('power button: sleep');
    _feedback.run(_feedback.sleep());
  }

  /// Press of the screenshot button: capture a PNG and confirm with a toast.
  Future<void> _captureScreenshot() async {
    final port = ref.read(screenshotPortProvider);
    final strings = _feedback.strings;
    if (!port.isSupported) {
      _feedback.error(strings.text('Screenshots are not supported here'));
      return;
    }
    try {
      final name = await port.capture();
      if (!ref.mounted) return;
      _feedback.say(strings.labelled('Screenshot saved', name));
    } on Object catch (e) {
      if (!ref.mounted) return;
      Log.app.warning('screenshot failed', e);
      _feedback.error(strings.labelled('Could not take screenshot', e));
    }
  }

  ActiveInputSurface _activeSurface() {
    final textEntry = ref.read(textEntryProvider);
    return resolveInputSurface(
      mode: state,
      lifecycle: _lifecycle,
      textEntrySession: textEntry == null
          ? null
          : ref.read(textEntryProvider.notifier).session,
      modal: ref.read(modalProvider),
      overlay: ref.read(overlayProvider),
    );
  }

  static const _volumeRepeatSurface = #volume;

  /// Token of the surface a repeated direction would act on; null when the
  /// launcher must stay still (transition, application in the foreground).
  Object? _repeatSurface() => switch (_activeSurface()) {
    TransitioningSurface() ||
    PendingLaunchSurface() ||
    StartingLaunchSurface() ||
    BlockedByAppSurface() => null,
    TextEntrySurface(:final session) => ('text entry', session),
    ModalSurface(:final modal) => (
      state,
      modal.runtimeType,
      ref.read(overlayProvider) != null,
    ),
    GuideOverlaySurface() => (ShellMode.home, null, true),
    RouteSurface(:final mode) => (mode, null, false),
  };

  bool _isLifecycleTransitioning(LifecycleControllerPort? lifecycle) =>
      lifecycle?.guideState == GuideSessionState.acquiring ||
      lifecycle?.guideState == GuideSessionState.returning;

  /// An active application (not a retained session) owns the screen: the home
  /// view must not react behind it.
  bool _isHomeBlockedByActiveApp(
    LifecycleControllerPort? lifecycle,
    Object? overlay,
  ) =>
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

  void _handleModal(NavKey key, Object modal) {
    switch (modal) {
      case final QuickMenuState menu:
        _quickMenu.handle(key, menu);
      case final PowerMenuState menu:
        _power.handle(key, menu);
      case final PowerConfirmState confirm:
        _power.handleConfirm(key, confirm);
      case final OptionsMenuState menu:
        _options.handle(key, menu);
      case final SessionSwitchState prompt:
        _sessionSwitch.handle(key, prompt);
      case final SwitchGameState list:
        _switchGame.handle(key, list);
      case final CloseGameState prompt:
        _closeGame.handle(key, prompt);
      case final RemoveConfirmState prompt:
        _removeConfirm.handle(key, prompt);
      case HelpBubbleState():
        // Read-only: either face button closes it.
        if (key == NavKey.a || key == NavKey.b) {
          _feedback.closeModal(SoundEffect.menuClose);
        }
    }
  }

  /// Shared entry point for gamepad events and foreground keyboard shortcuts.
  void navigate(NavKey key) {
    // Volume keys work everywhere, above a running application too.
    if (key == NavKey.volumeUp || key == NavKey.volumeDown) {
      _quickMenu.stepVolume(key == NavKey.volumeUp ? 1 : -1);
      return;
    }
    if (key == NavKey.screenshot) {
      unawaited(_captureScreenshot());
      return;
    }
    final lifecycle = _lifecycle;
    final surface = _activeSurface();
    if (surface is TransitioningSurface) {
      return;
    }
    // Before the key acts: A presses the element under the cursor, not what
    // it is about to open.
    final feedback = ref.read(focusFeedbackProvider)..lastKey = key;
    if (key == NavKey.a) feedback.press();
    // The virtual keyboard is above everything and owns every other key.
    if (surface is TextEntrySurface) return _textEntry.handle(key);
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
          guide != GuideSessionState.open ||
          surface is ModalSurface && surface.modal is QuickMenuState) {
        _quickMenu.toggle();
      }
      return;
    }
    switch (surface) {
      case TransitioningSurface() || BlockedByAppSurface():
        return;
      case TextEntrySurface():
        _textEntry.handle(key);
      case ModalSurface(:final modal):
        _handleModal(key, modal);
      case PendingLaunchSurface():
        // B during a Steam start (no process followed yet) gives up waiting.
        if (key == NavKey.b) {
          _feedback.sfx(SoundEffect.back);
          lifecycle?.cancelPendingLaunch();
        } else if (key == NavKey.y && state == ShellMode.home) {
          _requestLaunchProfileLatch(lifecycle);
        }
      case StartingLaunchSurface():
        // B gives up a start that takes too long: SIGTERM to the group, then
        // SIGKILL after `close_timeout_ms`.
        if (key == NavKey.b) {
          _feedback.sfx(SoundEffect.back);
          _feedback.run(lifecycle?.closeActive());
        } else if (key == NavKey.y && state == ShellMode.home) {
          _requestLaunchProfileLatch(lifecycle);
        }
      case GuideOverlaySurface(:final choice):
        _overlay.handle(key, choice);
      case RouteSurface(:final mode):
        switch (mode) {
          case ShellMode.settings:
            _settings.handle(key);
          case ShellMode.controllers:
            _controllers.handle(key);
          case ShellMode.gameConfig:
            _gameConfig.handle(key);
          case ShellMode.home:
            _home.handle(key);
        }
    }
  }

  void _requestLaunchProfileLatch(LifecycleControllerPort? lifecycle) {
    if (lifecycle == null) return;
    final latch = ref.read(launchProfileLatchProvider.notifier);
    if (latch.request(lifecycle.snapshot.applicationId)) {
      _feedback.sfx(SoundEffect.select);
    }
  }

  // --- Tactile -------------------------------------------------------------

  /// Touch screen and pointer: see [TouchRouter].
  void touch(TouchTarget target) => _touch.touch(target);

  // --- Gestion des routes Settings / Controllers ----------------------------

  @override
  void openControllers() {
    _closeTextEntry();
    _home.resetConfirm();
    ref.read(overlayProvider.notifier).hide();
    Log.app.info('route: controllers');
    state = ShellMode.controllers;
    _input.rescan();
    _router.go('/controllers');
  }

  @override
  void leaveControllers() {
    _closeTextEntry();
    _home.resetConfirm();
    state = ShellMode.home;
    _router.go('/');
  }

  @override
  void openSettings() {
    _closeTextEntry();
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
    _closeTextEntry();
    final nav = ref.read(settingsNavProvider);
    if (nav.learning) _input.cancelLearn();
    ref.read(settingsNavProvider.notifier).setLearning(learning: false);
    ref.read(filePanelProvider.notifier).hide();
    ref.read(settingsNavProvider.notifier)
      ..dismissPrompt()
      ..closeSubPage();
    state = ShellMode.home;
    _router.go('/');
  }

  @override
  void openGameConfig({
    CatalogApplication? game,
    bool returnToSettings = false,
  }) {
    _closeTextEntry();
    _home.resetConfirm();
    ref.read(overlayProvider.notifier).hide();
    final nav = ref.read(gameConfigNavProvider.notifier);
    if (game != null) {
      nav.openForGame(game);
      Log.app.info('route: game-config (${game.id})');
    } else {
      nav.openGlobal(returnToSettings: returnToSettings);
      Log.app.info('route: game-config (global)');
    }
    state = ShellMode.gameConfig;
    _router.go('/game-config');
  }

  @override
  void leaveGameConfig() {
    _closeTextEntry();
    final nav = ref.read(gameConfigNavProvider);
    if (nav.returnToSettings) {
      state = ShellMode.settings;
      _router.go('/settings');
    } else {
      state = ShellMode.home;
      _router.go('/');
    }
  }

  void _onControllerSignal(ControllerSignal s) {
    Log.lifecycle.fine('controller signal: ${s.name}');
    // A structural signal dismisses the modal: Power, tile Options or the
    // close-session prompt. The virtual keyboard gives the keys back too.
    _modal.hide();
    _closeTextEntry();
    switch (s) {
      case ControllerSignal.pausedOverlay:
      case ControllerSignal.guideMenu:
        _feedback.sfx(SoundEffect.menuOpen);
        _leavePage();
        ref.read(overlayProvider.notifier).show();
      case ControllerSignal.home:
      case ControllerSignal.error:
        // `home` also ends a return to the game, which keeps its profile.
        if (!_applicationOnScreen) {
          unawaited(ref.read(perfProfileApplierProvider).enterHome());
        }
        _leavePage();
        ref.read(overlayProvider.notifier).hide();
      case ControllerSignal.launching:
        break;
    }
  }

  void _closeTextEntry() => ref.read(textEntryProvider.notifier).cancel();

  bool get _applicationOnScreen {
    final ctrl = _lifecycle;
    return ctrl != null &&
        ctrl.hasActive &&
        ctrl.guideState != GuideSessionState.retained;
  }

  /// Back to the home route: the signal decides about the Guide.
  void _leavePage() {
    switch (state) {
      case ShellMode.settings:
        leaveSettings();
      case ShellMode.controllers:
        leaveControllers();
      case ShellMode.gameConfig:
        leaveGameConfig();
      case ShellMode.home:
        break;
    }
  }

  Future<void> _onLearned(Binding learned) {
    if (state == ShellMode.controllers) {
      return ref.read(settingsActionsProvider).learnGuide(learned);
    }
    return ref.read(settingsActionsProvider).learned(learned);
  }
}

/// Whether an `InputService.onError` message should be shown as a toast.
///
/// Transient per-device evdev failures (InputPlumber hiding raw source nodes
/// with mode `000` -> `EACCES`, or nodes vanishing mid-scan -> `ENXIO`/`ENODEV`/
/// `ENOENT`) are always logged, but never toasted since they do not affect
/// gameplay or navigation.
bool shouldToastInputError(String message) {
  if (!message.startsWith('Cannot read input device /dev/input/event')) {
    return true;
  }
  const transientMarkers = [
    'EACCES',
    'Permission denied',
    'POSIX errno: 6', // ENXIO: vanished mid-scan
    'POSIX errno: 19', // ENODEV: unplugged mid-scan
    'POSIX errno: 2', // ENOENT: gone before open
    'No such device',
    'No such file',
  ];
  return !transientMarkers.any(message.contains);
}
