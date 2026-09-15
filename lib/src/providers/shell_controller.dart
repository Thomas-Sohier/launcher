// Shell orchestration layer — the input router + mode coordinator.
//
// This is the old `_LauncherAppState` logic, extracted into a Riverpod service:
// it wires input/controller streams to intents and routes navigation by mode
// (home grid · pause overlay · settings route). Its own state is a single enum
// — whether the shell is in home or settings mode.
// Everything else lives in the focused notifiers it drives.

import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/router.dart';
import 'package:switch_launcher/src/app/shell_mode.dart';
import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/catalog/catalog_provider.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/settings/application/moonlight_settings_provider.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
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
            case SettingsRowAction.reassignGuide:
              _input.learnNext();
              notifier.setLearning(true);
            case SettingsRowAction.cycleLanguage:
              _cycleLanguage();
            case SettingsRowAction.cycleAccent:
              _cycleAccent();
            case SettingsRowAction.cycleTileRatio:
              _cycleTileRatio();
            case SettingsRowAction.cycleFolderSources:
              _cycleFolderSources();
            case SettingsRowAction.discoverMoonlightHost:
              _discoverMoonlightHost();
            case SettingsRowAction.pairMoonlightHost:
              _pairMoonlightHost();
            case SettingsRowAction.cycleMoonlightHost:
              _cycleMoonlightHost();
            case SettingsRowAction.cycleMoonlightProfile:
              _cycleMoonlightProfile();
            case SettingsRowAction.cycleMoonlightApplication:
              _cycleMoonlightApplication();
            case SettingsRowAction.refreshMoonlightCatalog:
              ref.invalidate(moonlightApplicationsProvider);
              ref.invalidate(moonlightCatalogProvider);
              _toast('Refreshing Moonlight applications…');
            case SettingsRowAction.cycleMoonlightCodec:
              _cycleMoonlightOption(MoonlightStreamOption.codec);
            case SettingsRowAction.toggleMoonlightHdr:
              _cycleMoonlightOption(MoonlightStreamOption.hdr);
            case SettingsRowAction.cycleMoonlightRotation:
              _cycleMoonlightOption(MoonlightStreamOption.rotation);
            case SettingsRowAction.cycleMoonlightRemote:
              _cycleMoonlightOption(MoonlightStreamOption.remote);
            case SettingsRowAction.toggleMoonlightLocalAudio:
              _cycleMoonlightOption(MoonlightStreamOption.localAudio);
            case SettingsRowAction.cycleMoonlightSurround:
              _cycleMoonlightOption(MoonlightStreamOption.surround);
            case SettingsRowAction.toggleMoonlightGameSettings:
              _cycleMoonlightOption(MoonlightStreamOption.gameSettings);
            case SettingsRowAction.toggleMoonlightUnsupported:
              _cycleMoonlightOption(MoonlightStreamOption.unsupported);
            case SettingsRowAction.toggleMoonlightQuitAfter:
              _cycleMoonlightOption(MoonlightStreamOption.quitAfter);
            case SettingsRowAction.toggleMoonlightViewOnly:
              _cycleMoonlightOption(MoonlightStreamOption.viewOnly);
            case SettingsRowAction.toggleMoonlightMouseEmulation:
              _cycleMoonlightOption(MoonlightStreamOption.mouseEmulation);
            case SettingsRowAction.toggleMoonlightWindowed:
              _cycleMoonlightOption(MoonlightStreamOption.windowed);
            case SettingsRowAction.cycleMoonlightPlatform:
              _cycleMoonlightOption(MoonlightStreamOption.platform);
            case SettingsRowAction.cycleMoonlightLogLevel:
              _cycleMoonlightOption(MoonlightStreamOption.logLevel);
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

  void _cycleLanguage() {
    final settings = ref.read(settingsProvider);
    const choices = ['auto', 'fr', 'en'];
    final current = choices.indexOf(settings.language);
    final language = choices[(current + 1) % choices.length];
    _saveSettings(settings.copyWith(language: language),
        confirmation: 'Language: $language');
  }

  void _cycleAccent() {
    final settings = ref.read(settingsProvider);
    final next = nextAccentChoice(settings.accent);
    _saveSettings(settings.copyWith(accent: next.color),
        confirmation: 'Accent colour: ${next.label}');
  }

  void _cycleFolderSources() {
    final settings = ref.read(settingsProvider);
    const choices = <Set<String>>[
      {},
      {'local'},
      {'moonlight'},
      {'local', 'moonlight'}
    ];
    final known = settings.folderSources
        .where((v) => v == 'local' || v == 'moonlight')
        .toSet();
    final current = choices.indexWhere((choice) => setEquals(choice, known));
    final next = choices[(current + 1) % choices.length];
    final unknown =
        settings.folderSources.where((v) => v != 'local' && v != 'moonlight');
    final updated = {...unknown, ...next};
    const labels = ['Aucun', 'PC local', 'Moonlight', 'Les deux'];
    _saveSettings(settings.copyWith(folderSources: updated),
        confirmation:
            'Organisation en dossiers : ${labels[(current + 1) % labels.length]}');
  }

  void _cycleTileRatio() {
    final settings = ref.read(settingsProvider);
    final next = nextTileRatioChoice(settings.tileAspectRatio);
    _saveSettings(settings.copyWith(tileAspectRatio: next.ratio),
        confirmation: 'Tile shape: ${next.label}');
  }

  Future<void> _saveSettings(Settings settings,
      {required String confirmation}) async {
    try {
      await ref.read(configProvider.notifier).saveSettings(settings);
      _toast(confirmation);
    } catch (e) {
      _toast('Could not save setting: $e');
    }
  }

  Future<void> _discoverMoonlightHost() async {
    _toast('Searching for Sunshine…');
    try {
      final host =
          await ref.read(moonlightSettingsProvider.notifier).discoverHost();
      _toast(host == null
          ? 'No Sunshine host found'
          : 'Sunshine host found: ${host.name}');
    } catch (e) {
      _toast('Moonlight discovery failed: $e');
    }
  }

  Future<void> _pairMoonlightHost() async {
    final config = ref.read(moonlightSettingsProvider).value;
    if (config?.selectedHost == null) {
      _toast('Discover or select a Sunshine host first');
      return;
    }
    final pin = Random.secure().nextInt(10000).toString().padLeft(4, '0');
    final navigation = ref.read(settingsNavProvider.notifier);
    navigation.setPairingPin(pin);
    try {
      await ref.read(moonlightSettingsProvider.notifier).pairSelectedHost(pin);
      _toast('Moonlight paired successfully');
    } catch (e) {
      _toast('Moonlight pairing failed: $e');
    } finally {
      navigation.setPairingPin(null);
    }
  }

  Future<void> _cycleMoonlightHost() async {
    try {
      final name =
          await ref.read(moonlightSettingsProvider.notifier).nextHost();
      _toast(name == null
          ? 'Add a host to moonlight.toml first'
          : 'Moonlight host: $name');
    } catch (e) {
      _toast('Could not save Moonlight host: $e');
    }
  }

  Future<void> _cycleMoonlightApplication() async {
    try {
      final config = ref.read(moonlightSettingsProvider).value;
      final host = config?.selectedHost;
      if (host == null) {
        _toast('Select a Sunshine host first');
        return;
      }
      final apps = await ref
          .read(moonlightHelperClientProvider)
          .applications(host.address);
      final title = await ref
          .read(moonlightSettingsProvider.notifier)
          .selectApplication(apps);
      if (title != null) _toast('Moonlight application: $title');
    } catch (e) {
      _toast('Could not load applications: $e');
    }
  }

  Future<void> _cycleMoonlightProfile() async {
    try {
      final label =
          await ref.read(moonlightSettingsProvider.notifier).nextProfile();
      if (label != null) _toast('Stream quality: $label');
    } catch (e) {
      _toast('Could not save Moonlight profile: $e');
    }
  }

  Future<void> _cycleMoonlightOption(MoonlightStreamOption option) async {
    try {
      await ref
          .read(moonlightSettingsProvider.notifier)
          .cycleStreamOption(option);
      _toast('Moonlight option updated');
    } catch (e) {
      _toast('Could not save Moonlight option: $e');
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
    if (action == DockAction.settings) {
      openSettings();
      return;
    }
    _toast('Dock action: ${action.name} (not implemented in V1)');
  }

  // --- Gestion de la route Settings & Apprentissage (§5.5, §7) --------------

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
        }
        ref.read(overlayProvider.notifier).show(OverlayChoice.resume);
      case ControllerSignal.home:
      case ControllerSignal.error:
        ref.read(overlayProvider.notifier).hide();
      case ControllerSignal.launching:
        break;
    }
  }

  Future<void> _onLearned(Binding learned) async {
    final nav = ref.read(settingsNavProvider);
    if (!nav.learning) return;

    // Décodage défensif des touches de secours
    final settings = ref.read(settingsProvider);
    final fallbackList = <Binding>[];
    for (final raw in settings.fallbackBindings) {
      try {
        fallbackList.add(Binding.decode(raw));
      } catch (e) {
        developer.log('Skipping malformed fallback: "$raw"',
            name: 'ShellController');
      }
    }

    _input.setBindings([learned, ...fallbackList]);

    // Persistance asynchrone sécurisée
    try {
      await ref.read(configProvider.notifier).saveGuideBinding(learned);
      _toast('Guide set to: ${learned.describe()}');
    } catch (e) {
      _toast('Guide learned but could not be saved: $e');
    } finally {
      // Garantit la réactivation de l'interface même si l'I/O disque a échoué
      ref.read(settingsNavProvider.notifier).setLearning(false);
    }
  }
}
