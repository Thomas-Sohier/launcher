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
import 'package:launcher_audio/launcher_audio.dart';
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
import 'package:switch_launcher/src/app/shell/input_error_reporter.dart';
import 'package:switch_launcher/src/app/shell/input_surface.dart';
import 'package:switch_launcher/src/app/shell/session_follower.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_search_state.dart';
import 'package:switch_launcher/src/features/artwork_search/models/cover_actions_state.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/home/application/launch_profile_latch.dart';
import 'package:switch_launcher/src/features/idle/application/screen_blanker.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/close_game_state.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/features/power/models/power_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_exit_confirm_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/switch_game_state.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/phone_import_state.dart';
import 'package:switch_launcher/src/features/settings/models/remove_confirm_state.dart';
import 'package:switch_launcher/src/features/settings/models/settings_nav_state.dart';
import 'package:switch_launcher/src/features/settings/models/wifi_band_state.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/features/update/models/release_notes_state.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_controller_port.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/providers/audio_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/feedback_providers.dart';
import 'package:switch_launcher/src/providers/key_injector_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/providers/screenshot_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

/// État du Shell : pilote le mode actuel et coordonne les entrées manette.
final shellControllerProvider = NotifierProvider<ShellController, ShellMode>(
  ShellController.new,
);

class ShellController extends Notifier<ShellMode> implements ShellRoutes {
  GoRouter get _router => ref.read(goRouterProvider);

  // Câblage refait à chaque [build] : Riverpod réutilise l'instance du notifier.
  late ShellInput _feedback;
  late HomeInput _home;
  late OverlayInput _overlay;
  late SettingsInput _settings;
  late ControllersInput _controllers;
  late GameConfigInput _gameConfig;
  late PowerMenuInput _power;
  late OptionsMenuInput _options;
  late CoverActionsInput _coverActions;
  late ArtworkSearchInput _artworkSearch;
  late SessionSwitchInput _sessionSwitch;
  late SessionExitConfirmInput _sessionExitConfirm;
  late ReleaseNotesInput _releaseNotes;
  late PhoneImportInput _phoneImport;
  late QuickMenuInput _quickMenu;
  late SwitchGameInput _switchGame;
  late CloseGameInput _closeGame;
  late RemoveConfirmInput _removeConfirm;
  late WifiBandInput _wifiBand;
  late TextEntryInput _textEntry;
  late KeyRepeater _repeater;
  late KeyRepeater _volumeRepeater;
  late PowerButton _powerButton;
  late TouchRouter _touch;

  /// The full-screen game configuration was opened from Settings.
  bool _gameConfigInSettings = false;

  /// The Controllers page was opened from Settings, where B goes back.
  bool _controllersInSettings = false;

  static const _autoKeyboardCooldown = Duration(milliseconds: 1500);
  DateTime? _lastAutoKeyboardDismiss;
  bool _openingAutoKeyboard = false;
  bool _textInputFocused = false;
  Future<void>? _closingAutoKeyboard;

  ScreenBlanker get _blanker => ref.read(screenBlankerProvider);

  @override
  ShellMode build() {
    // Null au premier build ; ensuite la page affichée, que le routeur garde.
    final previous = stateOrNull;
    _feedback = ShellInput(ref);
    _home = HomeInput(ref, this, toggleQuickMenu: () => _quickMenu.toggle());
    _settings = SettingsInput(ref, this, launchApp: _home.launch);
    _controllers = ControllersInput(ref, this);
    _gameConfig = GameConfigInput(ref, this);
    _power = PowerMenuInput(ref);
    _options = OptionsMenuInput(ref, this, launch: _home.launch);
    _coverActions = CoverActionsInput(ref);
    _artworkSearch = ArtworkSearchInput(ref);
    _sessionSwitch = SessionSwitchInput(ref);
    _sessionExitConfirm = SessionExitConfirmInput(ref);
    _releaseNotes = ReleaseNotesInput(ref);
    _phoneImport = PhoneImportInput(ref);
    _quickMenu = QuickMenuInput(ref);
    _overlay = OverlayInput(ref, this);
    _switchGame = SwitchGameInput(ref);
    _closeGame = CloseGameInput(ref);
    _removeConfirm = RemoveConfirmInput(ref);
    _wifiBand = WifiBandInput(ref);
    _textEntry = TextEntryInput(ref);
    _touch = TouchRouter(
      ref,
      navigate: navigate,
      surface: _activeSurface,
      quickMenu: _quickMenu,
      textEntry: _textEntry,
      gameConfig: _gameConfig,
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

    // Suivi sans `watch` : un nouveau blanker ne reconstruit pas le shell.
    // L'écoute le garde actif, [_blanker] lit le courant.
    ref.listen(screenBlankerProvider, (_, _) {});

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
          case TextEntrySurface()
              when ref.read(textEntryProvider)?.externalMode == true:
            ref.read(textEntryProvider.notifier).cancel(notifyClose: false);
            _lifecycle?.handleGuide();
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
      input.onError.listen(ref.read(inputErrorReporterProvider).report),
      ref.read(textInputFocusProvider).focusChanges.listen(_onTextInputFocus),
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
      settingsProvider.select((s) => (s.sound.effects, s.sound.volume)),
      (_, next) {
        ref.read(soundEffectsProvider)
          ..enabled = next.$1
          ..volume = next.$2;
      },
      fireImmediately: true,
    );

    if (previous != null) return previous;
    _startUp();
    return ShellMode.home;
  }

  /// Une fois par notifier : avertissements et profil de performance.
  void _startUp() {
    // Avertissement compositeur après initialisation (traduit si structuré).
    final rawWarning = ref.read(compositorWarningProvider);
    if (rawWarning != null) {
      final failure = ref.read(compositorBootFailureProvider);
      scheduleMicrotask(() {
        if (!ref.mounted) return;
        final message = failure == null
            ? rawWarning
            : failure.detail == null || failure.detail!.isEmpty
            ? _feedback.strings.text(failure.reasonKey)
            : _feedback.strings.labelled(failure.reasonKey, failure.detail!);
        _feedback.error(message);
      });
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
    } else {
      final bootWarnings = ref.read(compositorBootWarningsProvider);
      if (bootWarnings.isNotEmpty) {
        scheduleMicrotask(() {
          if (!ref.mounted) return;
          for (final w in bootWarnings) {
            final text = switch (w) {
              CompositorWarning.secondaryXwaylandUnavailable =>
                _feedback.strings.text(
                  'Secondary Xwayland unavailable; some Steam games may not appear',
                ),
            };
            _feedback.say(text, severity: ToastSeverity.error);
          }
        });
      }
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

  void _dismissModal() {
    if (ref.read(modalProvider) is QuickMenuState) {
      unawaited(_quickMenu.close());
    } else {
      _modal.hide();
    }
  }

  void _handleModal(NavKey key, LauncherModal modal) {
    switch (modal) {
      case final QuickMenuState menu:
        _quickMenu.handle(key, menu);
      case final PowerMenuState menu:
        _power.handle(key, menu);
      case final PowerConfirmState confirm:
        _power.handleConfirm(key, confirm);
      case final OptionsMenuState menu:
        _options.handle(key, menu);
      case final CoverActionsState actions:
        _coverActions.handle(key, actions);
      case final ArtworkSearchState search:
        _artworkSearch.handle(key, search);
      case final SessionSwitchState prompt:
        _sessionSwitch.handle(key, prompt);
      case final SessionExitConfirmState prompt:
        _sessionExitConfirm.handle(key, prompt);
      case final SwitchGameState list:
        _switchGame.handle(key, list);
      case final CloseGameState prompt:
        _closeGame.handle(key, prompt);
      case final RemoveConfirmState prompt:
        _removeConfirm.handle(key, prompt);
      case final WifiBandState choice:
        _wifiBand.handle(key, choice);
      case final ReleaseNotesState notes:
        _releaseNotes.handle(key, notes);
      case PhoneImportState():
        _phoneImport.handle(key);
      case final TunnelConfirmState prompt:
        _phoneImport.handleConfirm(key, prompt);
      case HelpBubbleState():
        // Read-only: either face button closes it.
        if (key == NavKey.a || key == NavKey.b) {
          _feedback.closeModal(SoundEffect.menuClose);
        } else {
          _feedback.sfx(SoundEffect.boundary);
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
      // The first two already returned above.
      case TransitioningSurface() ||
          TextEntrySurface() ||
          BlockedByAppSurface():
        return;
      case ModalSurface(:final modal):
        _handleModal(key, modal);
      case PendingLaunchSurface():
        // B during a Steam start (no process followed yet) gives up waiting.
        if (key == NavKey.b) {
          _feedback.sfx(SoundEffect.back);
          lifecycle?.cancelPendingLaunch();
        } else if (key == NavKey.y && state == ShellMode.home) {
          _requestLaunchProfileLatch(lifecycle);
        } else {
          _feedback.sfx(SoundEffect.boundary);
        }
      case StartingLaunchSurface():
        // B gives up a start that takes too long: SIGTERM to the group, then
        // SIGKILL after `close_timeout_ms`.
        if (key == NavKey.b) {
          _feedback.sfx(SoundEffect.back);
          _feedback.run(lifecycle?.closeActive());
        } else if (key == NavKey.y && state == ShellMode.home) {
          _requestLaunchProfileLatch(lifecycle);
        } else {
          _feedback.sfx(SoundEffect.boundary);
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
    final id = lifecycle?.snapshot.applicationId;
    final requested =
        id != null && ref.read(launchProfileLatchProvider.notifier).request(id);
    _feedback.sfx(requested ? SoundEffect.select : SoundEffect.boundary);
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
    _controllersInSettings = state == ShellMode.settings;
    state = ShellMode.controllers;
    _input.rescan();
    _router.go('/controllers');
  }

  @override
  void leaveControllers() {
    _closeTextEntry();
    _home.resetConfirm();
    if (_controllersInSettings) {
      _controllersInSettings = false;
      return _returnToSettings();
    }
    state = ShellMode.home;
    _router.go('/');
  }

  /// Settings is where it was left: no `enter()`.
  void _returnToSettings() {
    state = ShellMode.settings;
    _router.go('/settings');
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
    if (ref.read(settingsNavProvider).activity is LearningButton) {
      _input.cancelLearn();
    }
    ref.read(settingsNavProvider.notifier).stopLearning();
    ref.read(filePanelProvider.notifier).hide();
    final settingsNav = ref.read(settingsNavProvider.notifier)..dismissPrompt();
    while (settingsNav.closeSubPage()) {}
    ref.read(gameConfigNavProvider.notifier).openGlobal();
    state = ShellMode.home;
    _router.go('/');
  }

  @override
  void openGameConfig({required CatalogApplication game}) {
    _closeTextEntry();
    _home.resetConfirm();
    ref.read(overlayProvider.notifier).hide();
    ref.read(gameConfigNavProvider.notifier).openForGame(game);
    _gameConfigInSettings = false;
    Log.app.info('route: game-config (${game.id})');
    state = ShellMode.gameConfig;
    _router.go('/game-config');
  }

  @override
  void expandGameConfig() {
    _closeTextEntry();
    ref
        .read(gameConfigNavProvider.notifier)
        .focusArea(GameConfigArea.categories);
    _gameConfigInSettings = true;
    Log.app.info('route: game-config (from settings)');
    state = ShellMode.gameConfig;
    _router.go('/game-config');
  }

  @override
  void leaveGameConfig() {
    _closeTextEntry();
    if (_gameConfigInSettings) {
      _gameConfigInSettings = false;
      return _returnToSettings();
    }
    // The next page opened from Settings starts from the global profile.
    ref.read(gameConfigNavProvider.notifier).openGlobal();
    state = ShellMode.home;
    _router.go('/');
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
        // Kept here even though SessionFollower handles terminal states:
        // SessionFollower intentionally skips enterHome() when guideState is
        // `retained`, so this covers returning to the launcher with a retained
        // session (and `home` also ends a return to the game, which keeps its
        // profile).
        if (!_applicationOnScreen) {
          unawaited(ref.read(perfProfileApplierProvider).enterHome());
        }
        _leavePage();
        ref.read(overlayProvider.notifier).hide();
      case ControllerSignal.launching:
        break;
    }
  }

  void _closeTextEntry() =>
      ref.read(textEntryProvider.notifier).cancel(notifyClose: false);

  void _trackClosingQuickMenu(LifecycleControllerPort ctrl) {
    final closing = ctrl.closeQuickMenu();
    _closingAutoKeyboard = closing;
    unawaited(
      closing.whenComplete(() {
        if (identical(_closingAutoKeyboard, closing)) {
          _closingAutoKeyboard = null;
        }
      }),
    );
  }

  void _onTextInputFocus(bool focused) {
    _textInputFocused = focused;
    if (!focused) {
      if (ref.read(textEntryProvider)?.externalMode == true) {
        ref.read(textEntryProvider.notifier).cancel(notifyClose: false);
        final ctrl = _lifecycle;
        if (ctrl != null) _trackClosingQuickMenu(ctrl);
      }
      return;
    }
    if (_openingAutoKeyboard || !_canAutoOpenKeyboard()) return;
    _openingAutoKeyboard = true;
    unawaited(_openAutoKeyboard());
  }

  bool _canAutoOpenKeyboard() {
    if (!ref.read(applicationOnScreenProvider)) return false;
    if (ref.read(overlayProvider) != null) return false;
    if (ref.read(modalProvider) != null) return false;
    if (ref.read(textEntryProvider) != null) return false;
    final dismissedAt = _lastAutoKeyboardDismiss;
    if (dismissedAt != null &&
        ref.read(clockProvider)().difference(dismissedAt) <
            _autoKeyboardCooldown) {
      return false;
    }
    return true;
  }

  Future<void> _openAutoKeyboard() async {
    try {
      while (_closingAutoKeyboard != null) {
        final closing = _closingAutoKeyboard!;
        await closing;
        if (!ref.mounted) return;
      }
      if (!_textInputFocused || !_canAutoOpenKeyboard()) return;
      final injector = ref.read(keyInjectorProvider);
      if (!await injector.isAvailable()) return;
      if (!ref.mounted || !_textInputFocused || !_canAutoOpenKeyboard()) return;
      final ctrl = _lifecycle;
      if (ctrl != null && !await ctrl.openQuickMenu()) return;
      if (!ref.mounted || !_textInputFocused || !_canAutoOpenKeyboard()) {
        if (ctrl != null) {
          if (ref.mounted) {
            _trackClosingQuickMenu(ctrl);
          } else {
            unawaited(ctrl.closeQuickMenu());
          }
        }
        return;
      }
      ref
          .read(textEntryProvider.notifier)
          .openExternal(
            title: _feedback.strings.text('Virtual keyboard'),
            injector: injector,
            onClose: () {
              _lastAutoKeyboardDismiss = ref.read(clockProvider)();
              final lifecycle = _lifecycle;
              if (lifecycle != null) _trackClosingQuickMenu(lifecycle);
            },
          );
    } finally {
      _openingAutoKeyboard = false;
    }
  }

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
        final overSettings = _controllersInSettings;
        leaveControllers();
        if (overSettings) leaveSettings();
      case ShellMode.gameConfig:
        final overSettings = _gameConfigInSettings;
        leaveGameConfig();
        if (overSettings) leaveSettings();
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
