// switch_launcher — application shell (top level).
//
// Wires every layer together (§4 architecture):
//   config → input (evdev/FFI) → Sway IPC → lifecycle (AppController) → UI.
//
// The shell owns input routing and the home/overlay mode switch; it delegates
// all process/window work to AppController. It is designed to fail soft: if
// config or Sway are unavailable it shows a diagnostic screen instead of
// crashing, because the launcher runs under a systemd supervisor (§9) that
// would otherwise restart-loop.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'src/config/config_loader.dart';
import 'src/config/config_model.dart';
import 'src/input/binding.dart';
import 'src/input/input_service.dart';
import 'src/lifecycle/app_controller.dart';
import 'src/lifecycle/lifecycle_state.dart';
import 'src/sway/sway_ipc.dart';
import 'src/ui/focus_controller.dart';
import 'src/ui/home_screen.dart';
import 'src/ui/overlay_menu.dart';
import 'src/ui/settings_page.dart';
import 'src/ui/theme.dart';

/// Minimal default config seeded on first run if none exists.
const String _defaultConfig = '''
[settings]
user_name = "Kiosk"
accent = "#00E5FF"
guide_binding = "GAMEPAD_BTN_MODE"

[[menu]]
name = "Apps"
''';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _Bootstrap());
}

/// Boots the backend asynchronously and swaps in the real UI when ready.
class _Bootstrap extends StatefulWidget {
  const _Bootstrap();
  @override
  State<_Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<_Bootstrap> {
  late final Future<Backend> _future = _boot();

  Future<Backend> _boot() async {
    final loader = ConfigLoader();
    await loader.seedIfMissing(_defaultConfig);
    final config = await loader.load();

    // Input subsystem (works without Sway; the UI is still navigable).
    final input = InputService();
    final bindings = <Binding>[
      Binding.decode(config.settings.guideBinding),
      for (final b in config.settings.fallbackBindings) Binding.decode(b),
    ];
    await input.start(bindings);

    // Sway IPC — command + event connections.
    AppController? controller;
    String? swayWarning;
    try {
      final cmd = await SwayCommandClient.connect();
      final evt = await SwayEventClient.subscribe(['window']);
      controller = AppController(
        sway: cmd,
        events: evt,
        settings: config.settings,
      );
      await controller.recoverOrphans(); // §6.13
    } catch (e) {
      swayWarning = 'Sway IPC unavailable: $e\n'
          'Launching apps is disabled; the menu is still navigable.';
    }

    return Backend(
      config: config,
      loader: loader,
      input: input,
      controller: controller,
      swayWarning: swayWarning,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Backend>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          return _DiagnosticApp(message: 'Startup failed:\n${snap.error}');
        }
        if (!snap.hasData) {
          return const _DiagnosticApp(message: 'Starting…', spinner: true);
        }
        return LauncherApp(backend: snap.data!);
      },
    );
  }
}

class Backend {
  Backend({
    required this.config,
    required this.loader,
    required this.input,
    required this.controller,
    required this.swayWarning,
  });

  final LauncherConfig config;
  final ConfigLoader loader;
  final InputService input;
  final AppController? controller;
  final String? swayWarning;
}

class LauncherApp extends StatefulWidget {
  const LauncherApp({super.key, required this.backend});
  final Backend backend;

  @override
  State<LauncherApp> createState() => _LauncherAppState();
}

class _LauncherAppState extends State<LauncherApp> {
  late final LauncherTheme _theme =
      LauncherTheme(widget.backend.config.settings);
  late final FocusController _focus =
      FocusController(widget.backend.config.sections);
  late final SettingsController _settingsCtrl =
      SettingsController(guideBinding: _guideBinding);

  final List<StreamSubscription<dynamic>> _subs = [];

  // Pause overlay: null == hidden, else the highlighted choice (§5.5).
  final ValueNotifier<OverlayChoice?> _overlay = ValueNotifier(null);
  final ValueNotifier<String?> _toast = ValueNotifier(null);

  /// True while the `/settings` route is active — input is routed there.
  bool _atSettings = false;

  late Binding _guideBinding =
      Binding.decode(widget.backend.config.settings.guideBinding);

  // Routes: home (with pause overlay) and the Switch-style settings page (§5.5).
  late final GoRouter _router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, __) => _buildHome()),
      GoRoute(
        path: '/settings',
        builder: (_, __) => Scaffold(
          backgroundColor: _theme.background,
          body: SettingsPage(
            controller: _settingsCtrl,
            settings: _settings,
            theme: _theme,
          ),
        ),
      ),
    ],
  );

  Settings get _settings => widget.backend.config.settings;
  AppController? get _controller => widget.backend.controller;
  InputService get _input => widget.backend.input;
  String get _assetsRoot => _assetsRootFor(widget.backend.loader.configPath);

  static String _assetsRootFor(String configPath) {
    final dir = configPath.substring(0, configPath.lastIndexOf('/'));
    return dir; // relative icons resolve next to config.toml
  }

  @override
  void initState() {
    super.initState();
    _subs.add(_input.onKey.listen(_onNav));
    _subs.add(_input.onGuide.listen((_) => _controller?.handleGuide()));
    _subs.add(_input.onActivity.listen((_) => _onActivity()));
    _subs.add(_input.onLearned.listen(_onLearned));
    _subs.add(_input.onDevices.listen((list) {
      _settingsCtrl.setGamepadCount(list.where((d) => d.isGamepad).length);
    }));

    final ctrl = _controller;
    if (ctrl != null) {
      _subs.add(ctrl.onSignal.listen(_onControllerSignal));
      _subs.add(ctrl.onError.listen(_showToast));
    }
    if (widget.backend.swayWarning != null) {
      WidgetsBinding.instance.addPostFrameCallback(
          (_) => _showToast(widget.backend.swayWarning!));
    }
  }

  void _onControllerSignal(ControllerSignal s) {
    switch (s) {
      case ControllerSignal.pausedOverlay:
        if (_atSettings) _leaveSettings(showOverlay: false);
        _overlay.value = OverlayChoice.resume;
        break;
      case ControllerSignal.home:
      case ControllerSignal.error:
        _overlay.value = null;
        break;
      case ControllerSignal.launching:
        break;
    }
  }

  // Gamepad/keyboard navigation routing (§5.2).
  void _onNav(NavEvent e) {
    if (!e.isDown) return; // act on press edge
    if (_atSettings) {
      _onSettingsNav(e.key);
      return;
    }
    if (_overlay.value != null) {
      _onOverlayNav(e.key);
      return;
    }
    switch (e.key) {
      case NavKey.left:
        _focus.left();
        break;
      case NavKey.right:
        _focus.right();
        break;
      case NavKey.up:
        _focus.up();
        break;
      case NavKey.down:
        _focus.down();
        break;
      case NavKey.l:
      case NavKey.minus:
        _focus.previousSection();
        break;
      case NavKey.r:
      case NavKey.plus:
        _focus.nextSection();
        break;
      case NavKey.a:
        _confirm();
        break;
      case NavKey.b:
        // Back — nothing above home in V1.
        break;
      case NavKey.x:
      case NavKey.y:
        // Reserved for contextual actions (favourite/info) — §5.2.
        break;
    }
  }

  void _onOverlayNav(NavKey key) {
    const order = OverlayMenu.order;
    final current = _overlay.value ?? OverlayChoice.resume;
    var idx = order.indexOf(current);
    switch (key) {
      case NavKey.up:
        idx = (idx - 1 + order.length) % order.length;
        _overlay.value = order[idx];
        break;
      case NavKey.down:
        idx = (idx + 1) % order.length;
        _overlay.value = order[idx];
        break;
      case NavKey.a:
        _confirmOverlay(current);
        break;
      case NavKey.b:
        _controller?.resume(); // B = quick resume
        break;
      default:
        break;
    }
  }

  // --- Settings route + learning mode (§5.5, §7) ---------------------------

  void _openSettings() {
    _settingsCtrl.enter();
    _settingsCtrl.setGuide(_guideBinding);
    _overlay.value = null; // hide the pause overlay while in settings
    _atSettings = true;
    _input.rescan(); // refresh the "detected controllers" count
    _router.go('/settings');
  }

  void _leaveSettings({bool showOverlay = true}) {
    if (_settingsCtrl.learning) _input.cancelLearn();
    _settingsCtrl.setLearning(false);
    _atSettings = false;
    _router.go('/');
    // If an app is still paused underneath, bring its pause overlay back.
    if (showOverlay && _controller?.state == LifecycleState.paused) {
      _overlay.value = OverlayChoice.resume;
    }
  }

  void _onSettingsNav(NavKey key) {
    final sc = _settingsCtrl;
    if (sc.learning) {
      // While learning, the isolate consumes gestures exclusively; B aborts
      // (may not arrive if it's captured as the gesture first).
      if (key == NavKey.b) {
        _input.cancelLearn();
        sc.setLearning(false);
      }
      return;
    }
    switch (key) {
      case NavKey.up:
        sc.up();
        break;
      case NavKey.down:
        sc.down();
        break;
      case NavKey.left:
        sc.backToSidebar();
        break;
      case NavKey.right:
        sc.intoContent();
        break;
      case NavKey.l:
      case NavKey.minus:
        sc.previousCategory();
        break;
      case NavKey.r:
      case NavKey.plus:
        sc.nextCategory();
        break;
      case NavKey.a:
        if (!sc.onContent) {
          sc.intoContent();
        } else if (sc.row.action == SettingsRowAction.reassignGuide) {
          _input.learnNext();
          sc.setLearning(true);
        }
        break;
      case NavKey.b:
        if (sc.onContent) {
          sc.backToSidebar();
        } else {
          _leaveSettings();
        }
        break;
      default:
        break;
    }
  }

  Future<void> _onLearned(Binding learned) async {
    if (!_settingsCtrl.learning) return; // stray event from an aborted session
    _guideBinding = learned;
    _settingsCtrl.setGuide(learned);
    // Apply live (guide + any configured keyboard fallbacks stay active).
    _input.setBindings([
      learned,
      for (final b in _settings.fallbackBindings) Binding.decode(b),
    ]);
    // Persist, touching only the guide_binding line (§7).
    try {
      await widget.backend.loader.saveGuideBinding(learned.encode());
    } catch (e) {
      _showToast('Guide learned but could not be saved: $e');
    }
    _settingsCtrl.setLearning(false);
    _showToast('Guide set to: ${learned.describe()}');
  }

  void _confirm() {
    if (_focus.region == FocusRegion.tiles) {
      final entry = _focus.selectedEntry;
      if (entry == null) return;
      final ctrl = _controller;
      if (ctrl == null) {
        _showToast('Cannot launch: Sway IPC unavailable.');
        return;
      }
      ctrl.launch(entry);
    } else {
      _onDockAction(_focus.selectedDock);
    }
  }

  void _confirmOverlay(OverlayChoice choice) {
    final ctrl = _controller;
    switch (choice) {
      case OverlayChoice.resume:
        ctrl?.resume();
        break;
      case OverlayChoice.quit:
        ctrl?.closeActive();
        break;
      case OverlayChoice.settings:
        _openSettings();
        break;
    }
  }

  void _onDockAction(DockAction action) {
    if (action == DockAction.settings) {
      _openSettings();
      return;
    }
    // V1: the remaining dock actions are placeholders (§5.1 composition
    // configurable — full sections land in M6).
    _showToast('Dock action: ${action.name} (not implemented in V1)');
  }

  void _onActivity() {
    // A gamepad emits no libinput events swayidle can see, so any controller
    // activity keeps the display awake (§8, Annexe A). The controller throttles
    // the actual IPC so this is safe to call on every input.
    _controller?.wakeDisplay();
  }

  void _showToast(String msg) {
    _toast.value = msg;
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted && _toast.value == msg) _toast.value = null;
    });
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _input.dispose();
    _controller?.dispose();
    _settingsCtrl.dispose();
    _overlay.dispose();
    _toast.dispose();
    super.dispose();
  }

  Widget _buildHome() {
    return Scaffold(
      backgroundColor: _theme.background,
      body: Stack(
        children: [
          HomeScreen(
            settings: _settings,
            theme: _theme,
            focus: _focus,
            assetsRoot: _assetsRoot,
          ),
          ValueListenableBuilder<OverlayChoice?>(
            valueListenable: _overlay,
            builder: (context, choice, _) {
              if (choice == null) return const SizedBox.shrink();
              return Positioned.fill(
                child: OverlayMenu(
                  theme: _theme,
                  appTitle: _controller?.active?.entry.title ?? '',
                  selected: choice,
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: _theme.material,
      routerConfig: _router,
      builder: (context, child) {
        // Global toast layer above every route.
        return Stack(
          children: [
            child ?? const SizedBox.shrink(),
            ValueListenableBuilder<String?>(
              valueListenable: _toast,
              builder: (context, msg, _) =>
                  msg == null ? const SizedBox.shrink() : _toastWidget(msg),
            ),
          ],
        );
      },
    );
  }

  Widget _toastWidget(String msg) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 24,
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _theme.accent.withValues(alpha: 0.4)),
          ),
          child: Text(msg,
              textAlign: TextAlign.center,
              style: TextStyle(color: _theme.onSurface, fontSize: 16)),
        ),
      ),
    );
  }
}

/// Fallback UI for startup errors / loading.
class _DiagnosticApp extends StatelessWidget {
  const _DiagnosticApp({required this.message, this.spinner = false});
  final String message;
  final bool spinner;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF000000),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (spinner) const CircularProgressIndicator(),
              if (spinner) const SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 18),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
