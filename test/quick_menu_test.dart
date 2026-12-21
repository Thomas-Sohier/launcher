import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/level_osd_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

import 'support/lifecycle_fakes.dart';

class _Port implements QuickSettingsPort {
  _Port({this.tdp = const TdpRange(min: 4, max: 30, current: 15), this.gpu});

  final TdpRange? tdp;
  final GpuClockRange? gpu;
  String profile = 'balanced';
  final calls = <String>[];
  bool failVolume = false;

  @override
  Future<QuickSettings> read() async => QuickSettings(
    brightness: 0.5,
    volume: 0.4,
    profiles: const ['low-power', 'balanced', 'performance'],
    profile: profile,
    tdp: tdp,
    gpuClock: gpu,
  );
  @override
  Future<void> setGpuClock(int? mhz) async => calls.add('g:$mhz');
  @override
  Future<void> setBrightness(double v) async => calls.add('b:$v');
  @override
  Future<void> setVolume(double v) async {
    if (failVolume) {
      throw const QuickSettingsException(QuickSetting.volume, 'no sink');
    }
    calls.add('v:$v');
  }

  @override
  Future<void> setPerformanceProfile(String id) async {
    profile = id;
    calls.add('p:$id');
  }

  @override
  Future<void> setTdp(int w) async => calls.add('t:$w');

  @override
  Future<void> dispose() async {}
}

class _Display implements DisplayPerfPort {
  final calls = <String>[];

  @override
  Future<DisplayPerfState> read() async => const DisplayPerfState(
    fpsLimit: 0,
    scalingFilter: ScalingFilter.linear,
    sharpness: 5,
  );
  @override
  Future<void> setFpsLimit(int fps) async => calls.add('fps:$fps');
  @override
  Future<void> setScalingFilter(ScalingFilter f) async =>
      calls.add('filter:${f.name}');
  @override
  Future<void> setSharpness(int l) async => calls.add('sharp:$l');
  @override
  Future<void> setRefreshRate(int hz) async {}
  @override
  Future<void> setScalingMode(ScalingMode m) async {}
  @override
  Future<void> setAllowTearing(bool a) async {}
  @override
  Future<void> setVrs(VrsMode m) async {}

  @override
  Future<void> dispose() async {}
}

class _FailingDisplay extends _Display {
  @override
  Future<void> setFpsLimit(int fps) async =>
      throw const DisplayPerfException(DisplayPerfSetting.fpsLimit, 'no x11');
}

class _Overlay implements PerfOverlayPort {
  final calls = <String>[];
  @override
  bool get isAvailable => true;
  @override
  Future<PerfOverlayLevel?> read() async => PerfOverlayLevel.off;
  @override
  Future<void> set(PerfOverlayLevel level) async => calls.add(level.name);
}

class _Running extends AppController {
  _Running()
    : super(
        compositor: NoopCompositor(),
        process: NoProcessPort(),
        pausedStore: MemoryPausedSessionStore(),
        options: const LifecycleOptions(
          launchTimeout: Duration(milliseconds: 10),
          closeTimeout: Duration(milliseconds: 10),
        ),
      );

  int opens = 0;
  int closes = 0;
  bool _open = false;

  @override
  bool get hasActive => true;
  @override
  LifecycleSnapshot get snapshot => const LifecycleSnapshot(
    state: LifecycleState.running,
    applicationId: 'steam:1',
    title: 'Hades',
  );
  @override
  bool get quickMenuOpen => _open;
  @override
  Future<bool> openQuickMenu() async {
    opens++;
    return _open = true;
  }

  @override
  Future<void> closeQuickMenu() async {
    closes++;
    _open = false;
  }
}

void main() {
  Future<(ProviderContainer, _Port, ShellController)> setUp({
    AppController? controller,
    _Port? port,
    _Display? display,
    _Overlay? overlay,
  }) async {
    final input = ManualInputService();
    await input.start([]);
    final p = port ?? _Port();
    final container = ProviderContainer(
      overrides: [
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(controller),
        compositorWarningProvider.overrideWithValue(null),
        quickSettingsPortProvider.overrideWithValue(p),
        displayPerfPortProvider.overrideWithValue(display ?? _Display()),
        perfOverlayPortProvider.overrideWithValue(overlay ?? _Overlay()),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await input.dispose();
    });
    return (container, p, container.read(shellControllerProvider.notifier));
  }

  test('the quick-menu key opens it on the home; B closes', () async {
    final (c, _, shell) = await setUp();
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    expect(c.read(quickMenuProvider), QuickRow.brightness);
    expect(c.read(quickSettingsProvider).volume, 0.4);
    shell.navigate(NavKey.b);
    await pumpEventQueue();
    expect(c.read(modalProvider), isNull);
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    expect(c.read(modalProvider), isNull);
  });

  test('quick tab rows move, left/right call the port', () async {
    final (c, port, shell) = await setUp();
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    shell.navigate(NavKey.down);
    shell.navigate(NavKey.left);
    await pumpEventQueue();
    expect(c.read(quickMenuProvider), QuickRow.volume);
    expect(port.calls, ['b:0.55', 'v:0.35']);
    shell.navigate(NavKey.down); // wraps inside the tab
    expect(c.read(quickMenuProvider), QuickRow.brightness);
  });

  test('L/R switch tabs; rows stay inside their tab', () async {
    final (c, _, shell) = await setUp();
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    shell.navigate(NavKey.r);
    // No game: the scope row is greyed out, the HUD comes first.
    expect(c.read(quickMenuProvider), QuickRow.overlay);
    shell.navigate(NavKey.r); // already there
    expect(c.read(quickMenuProvider), QuickRow.overlay);
    shell.navigate(NavKey.up); // wraps past the missing scope/GPU rows
    expect(c.read(quickMenuProvider), QuickRow.sharpness);
    shell.navigate(NavKey.l);
    expect(c.read(quickMenuProvider), QuickRow.brightness);
  });

  test('performance tab adjusts and records the global profile', () async {
    final (c, port, shell) = await setUp(
      port: _Port(
        gpu: const GpuClockRange(
          min: 800,
          max: 2700,
          current: 800,
          manual: false,
        ),
      ),
    );
    final display = c.read(displayPerfPortProvider) as _Display;
    final overlay = c.read(perfOverlayPortProvider) as _Overlay;
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    shell.navigate(NavKey.r);
    // scope is greyed out: overlay, fps, profile, tdp, gpu, filter, sharpness.
    expect(c.read(quickMenuProvider), QuickRow.overlay);
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    shell.navigate(NavKey.down);
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    shell.navigate(NavKey.down);
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    shell.navigate(NavKey.down);
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    shell.navigate(NavKey.down);
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    shell.navigate(NavKey.down);
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    shell.navigate(NavKey.down);
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    expect(overlay.calls, ['fps']);
    expect(display.calls, ['fps:30', 'filter:nearest', 'sharp:6']);
    expect(port.calls, ['p:performance', 't:16', 'g:800']);
    final global = (await c.read(perfProfilesProvider.future)).global;
    expect(global.fpsLimit, 30);
    expect(global.performanceProfile, 'performance');
    expect(global.tdpWatts, 16);
    expect(global.gpuClockMhz, 800);
    expect(global.scalingFilter, ScalingFilter.nearest);
    expect(global.sharpness, 6);
    expect(global.perfOverlayLevel, PerfOverlayLevel.fps);
  });

  test('on a game, scope "This game" records in its own profile', () async {
    final ctrl = _Running();
    final (c, _, shell) = await setUp(controller: ctrl);
    addTearDown(ctrl.dispose);
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    shell.navigate(NavKey.r);
    expect(c.read(quickMenuProvider), QuickRow.scope);
    expect(c.read(perfMenuProvider).perGame, isFalse);
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    expect(c.read(perfMenuProvider).perGame, isTrue);
    shell.navigate(NavKey.down); // HUD
    shell.navigate(NavKey.down); // FPS limit
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    var profiles = await c.read(perfProfilesProvider.future);
    expect(profiles.apps['steam:1']?.fpsLimit, 30);
    expect(profiles.global.fpsLimit, isNull);
    expect(c.read(perfMenuProvider).hasOverride, isTrue);
    shell.navigate(NavKey.up);
    shell.navigate(NavKey.up); // back on scope
    shell.navigate(NavKey.a); // reset to global
    await pumpEventQueue();
    profiles = await c.read(perfProfilesProvider.future);
    expect(profiles.apps, isEmpty);
    expect(c.read(perfMenuProvider).perGame, isFalse);
  });

  test('a failing display write becomes a toast', () async {
    final display = _FailingDisplay();
    final (c, _, shell) = await setUp(display: display);
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    shell.navigate(NavKey.r);
    shell.navigate(NavKey.down); // FPS limit
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    expect(c.read(toastProvider)?.severity, ToastSeverity.error);
    expect(c.read(toastProvider)?.message, contains('no x11'));
  });

  test('an unavailable TDP row is skipped', () async {
    final (c, _, shell) = await setUp(port: _Port(tdp: null));
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    shell.navigate(NavKey.r);
    shell.navigate(NavKey.down); // fps
    shell.navigate(NavKey.down); // profile
    shell.navigate(NavKey.down); // skips TDP and GPU
    expect(c.read(quickMenuProvider), QuickRow.scalingFilter);
  });

  test('a failed write becomes a translated toast', () async {
    final (c, port, shell) = await setUp(port: _Port()..failVolume = true);
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    shell.navigate(NavKey.down);
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    expect(port.calls, isEmpty);
    final toast = c.read(toastProvider);
    expect(toast?.severity, ToastSeverity.error);
    expect(toast?.message, contains('no sink'));
  });

  test(
    'above a running application it asks the controller, no pause',
    () async {
      final ctrl = _Running();
      final (c, _, shell) = await setUp(controller: ctrl);
      addTearDown(ctrl.dispose);
      shell.navigate(NavKey.quickMenu);
      await pumpEventQueue();
      expect(ctrl.opens, 1);
      expect(c.read(quickMenuProvider), QuickRow.brightness);
      shell.navigate(NavKey.quickMenu);
      await pumpEventQueue();
      expect(ctrl.closes, 1);
      expect(c.read(modalProvider), isNull);
    },
  );

  test('a volume key shows the level indicator, which hides by itself', () {
    fakeAsync((async) {
      late ProviderContainer c;
      late ShellController shell;
      setUp().then((r) => (c, _, shell) = r);
      async.flushMicrotasks();

      shell.navigate(NavKey.volumeUp);
      async.flushMicrotasks();
      expect(c.read(levelOsdProvider), const LevelOsd(LevelKind.volume, .45));

      shell.navigate(NavKey.volumeDown);
      async.flushMicrotasks();
      expect(c.read(levelOsdProvider), const LevelOsd(LevelKind.volume, .4));

      // Each change restarts the delay; then the box goes away.
      async.elapse(const Duration(milliseconds: 1400));
      expect(c.read(levelOsdProvider), isNotNull);
      async.elapse(const Duration(milliseconds: 200));
      expect(c.read(levelOsdProvider), isNull);
    });
  });

  test('inside the quick menu, which shows the level, no indicator', () async {
    final (c, _, shell) = await setUp();
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    shell.navigate(NavKey.right); // brightness
    shell.navigate(NavKey.volumeUp);
    await pumpEventQueue();
    expect(c.read(levelOsdProvider), isNull);
  });
}
