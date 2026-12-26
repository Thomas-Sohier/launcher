import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/audio/application/sound_player.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart'
    as opti_mod;
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/home/application/launch_profile_latch.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_applier.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/audio_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/connectivity_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/level_osd_provider.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/level_osd.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

import 'support/lifecycle_fakes.dart';

class _Port implements QuickSettingsPort {
  _Port({
    this.gpu,
    this.custom = false,
    this.tdpNeverAppears = false,
    this.cpuBoost,
    this.smtEnabled,
    this.cpuCores,
  });

  /// With [custom], the TDP only exists in the custom profile.
  TdpRange? tdp = const TdpRange(min: 4, max: 30, current: 15);
  final bool custom;
  final bool tdpNeverAppears;
  final GpuClockRange? gpu;
  bool? cpuBoost;
  bool? smtEnabled;
  CpuCoresRange? cpuCores;
  String profile = 'balanced';
  final calls = <String>[];
  bool failVolume = false;

  @override
  Future<double?> readBrightness() async => 0.5;

  @override
  Future<QuickSettings> read() async => QuickSettings(
    brightness: 0.5,
    volume: 0.4,
    profiles: ['low-power', 'balanced', 'performance', if (custom) 'custom'],
    profile: profile,
    tdp: await readTdp(),
    gpuClock: gpu,
    cpuBoost: cpuBoost,
    smtEnabled: smtEnabled,
    cpuCores: cpuCores,
  );
  @override
  Future<void> setGpuClock(int? mhz) async => calls.add('g:$mhz');
  @override
  Future<void> setCpuBoost({required bool enabled}) async {
    cpuBoost = enabled;
    calls.add('boost:$enabled');
  }

  @override
  Future<void> setSmt({required bool enabled}) async {
    smtEnabled = enabled;
    calls.add('smt:$enabled');
  }

  @override
  Future<void> setCpuCores(int count) async {
    cpuCores = cpuCores?.withCurrent(count);
    calls.add('cores:$count');
  }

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
  Future<void> setVolumeMuted({required bool muted}) async {
    if (failVolume) {
      throw const QuickSettingsException(QuickSetting.volume, 'no sink');
    }
    calls.add('mute:$muted');
  }

  @override
  Future<void> setPerformanceProfile(String id) async {
    profile = id;
    calls.add('p:$id');
  }

  @override
  Future<void> setTdp(int w) async {
    calls.add('t:$w');
    tdp = tdp?.withCurrent(w);
  }

  @override
  Future<TdpRange?> readTdp() async =>
      custom && (profile != 'custom' || tdpNeverAppears) ? null : tdp;

  @override
  Future<void> dispose() async {}
}

class _Pad implements ControllerProfilePort {
  final gyros = <GyroConfig>[];

  @override
  bool get isSupported => true;

  @override
  GyroFallbackCapabilities get gyroCapabilities =>
      const GyroFallbackCapabilities();

  @override
  Future<void> setTargetGamepad(GamepadTarget target) async {}

  @override
  Future<void> setPaddleMappings(Map<String, String> mappings) async {}

  @override
  Future<void> setGyroConfig(GyroConfig config) async => gyros.add(config);
}

class _Sounds extends SoundEffects {
  final played = <SoundEffect>[];

  @override
  void play(SoundEffect effect) => played.add(effect);
}

class _NothingMissing extends MissingEnhancementsNotifier {
  @override
  ValueMap<String, EnhancementStatus> build() => ValueMap(const {});

  @override
  Future<void> refresh() async {}
}

String _itemName(QuickItem item) => switch (item) {
  QuickRow() => item.name,
  QuickSectionToggle(:final id) => 'section:$id',
  QuickPin(:final option) => 'pin:${option.key}',
};

/// What a key changed: the menu, then the sounds, then the port calls.
String _outcome(QuickMenuState before, Object? after, List<Object> effects) => [
  if (after is! QuickMenuState)
    'closed'
  else ...[
    if (after.selected != before.selected) _itemName(after.selected),
    if (after.tab != before.tab) 'tab:${after.tab.name}',
    if (after.help != before.help) '${after.help == null ? '-' : '+'}help',
    if (after.advancedOpen != before.advancedOpen) 'advanced',
    if (after.expandedGraphics != before.expandedGraphics) 'engine',
    if (after.graphicsExpertsOpen != before.graphicsExpertsOpen) 'experts',
  ],
  ...effects,
].map((e) => e is SoundEffect ? '!${e.name}' : '$e').join(' ');

class _Display implements DisplayPerfPort {
  @override
  Future<int?> readActiveRate() async => null;

  _Display([
    this.filter = ScalingFilter.linear,
    this.fps = 0,
    this.screenRates = const [],
    this.refreshRate,
  ]);
  final ScalingFilter filter;
  final int fps;
  final List<int> screenRates;
  final int? refreshRate;
  final calls = <String>[];
  final refreshCalls = <int>[];

  @override
  Future<DisplayPerfState> read() async => DisplayPerfState(
    fpsLimit: fps,
    refreshRate: refreshRate,
    scalingFilter: filter,
    sharpness: 5,
    screenRates: screenRates,
  );
  @override
  Future<void> setFpsLimit(int fps) async => calls.add('fps:$fps');
  @override
  Future<void> setScalingFilter(ScalingFilter f) async =>
      calls.add('filter:${f.name}');
  @override
  Future<void> setSharpness(int l) async => calls.add('sharp:$l');
  @override
  Future<void> setRefreshRate(int hz) async => refreshCalls.add(hz);
  @override
  Future<void> setScalingMode(ScalingMode m) async {}
  @override
  Future<void> setAllowTearing({required bool allow}) async {}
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

class _EmptyDisplay extends _Display {
  @override
  Future<DisplayPerfState> read() async => const DisplayPerfState();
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

class _NoOverlay extends _Overlay {
  @override
  bool get isAvailable => false;
}

class _Running extends AppController {
  _Running({this.retained = false})
    : super(
        compositor: NoopCompositor(),
        process: NoProcessPort(),
        pausedStore: MemoryPausedSessionStore(),
        options: const LifecycleOptions(
          launchTimeout: Duration(milliseconds: 10),
          closeTimeout: Duration(milliseconds: 10),
        ),
      );

  final bool retained;
  LifecycleState _state = LifecycleState.running;
  final _states = StreamController<LifecycleState>.broadcast();

  void to(LifecycleState next) {
    _state = next;
    _states.add(next);
  }

  int opens = 0;
  int closes = 0;
  bool _open = false;

  @override
  bool get hasActive => true;
  @override
  LifecycleState get state => _state;
  @override
  Stream<LifecycleState> get onState => _states.stream;
  @override
  GuideSessionState get guideState =>
      retained ? GuideSessionState.retained : GuideSessionState.closed;
  @override
  LifecycleSnapshot get snapshot =>
      FollowedSession(state: _state, applicationId: 'steam:1', title: 'Hades');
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

class _Radios implements ConnectivityPort {
  ConnectivityStatus status = const ConnectivityStatus(
    wifi: true,
    bluetooth: true,
  );
  final calls = <String>[];

  @override
  Future<ConnectivityStatus> read() async => status;
  @override
  Stream<ConnectivityStatus> watch() => const Stream.empty();
  @override
  Future<void> setWifi({required bool on}) async {
    calls.add('wifi:$on');
    status = status.copyWith(wifi: on);
  }

  @override
  Future<void> setBluetooth({required bool on}) async {
    calls.add('bt:$on');
    status = status.copyWith(bluetooth: on);
  }

  @override
  Future<void> setAirplaneMode({required bool on}) async =>
      calls.add('air:$on');
}

class _NoAutoHomeApplier extends PerfProfileApplier {
  _NoAutoHomeApplier({
    required super.profiles,
    required super.display,
    required super.quick,
    required super.overlay,
    super.delay,
  });

  @override
  Future<List<PerfField>> enterHome() async => const [];
}

void main() {
  Future<(ProviderContainer, _Port, ShellController)> setUp({
    AppController? controller,
    _Port? port,
    _Display? display,
    _Overlay? overlay,
    _Radios? radios,
    SoundEffects? sounds,
    bool allEngines = false,
    ControllerProfilePort? pad,
    bool autoHomePowerSave = true,
    Duration Function()? clock,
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
        quickDelayProvider.overrideWithValue((_) async {}),
        if (pad != null) controllerProfilePortProvider.overrideWithValue(pad),
        if (sounds != null) soundEffectsProvider.overrideWithValue(sounds),
        if (allEngines)
          missingEnhancementsProvider.overrideWith(_NothingMissing.new),
        if (clock != null) monotonicClockProvider.overrideWithValue(clock),
        if (radios != null) connectivityPortProvider.overrideWithValue(radios),
        if (!autoHomePowerSave)
          perfProfileApplierProvider.overrideWith(
            (ref) => _NoAutoHomeApplier(
              profiles: () => ref.read(perfProfilesProvider.future),
              display: ref.read(displayPerfPortProvider),
              quick: ref.read(quickSettingsPortProvider),
              overlay: ref.read(perfOverlayPortProvider),
              delay: ref.read(quickDelayProvider),
            ),
          ),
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

  Future<void> press(ShellController shell, List<NavKey> keys) async {
    for (final key in keys) {
      shell.navigate(key);
      await pumpEventQueue();
    }
  }

  // Performance tab: Y jumps to performance, then tdp, then fpsLimit.
  const toFps = [NavKey.y, NavKey.down, NavKey.down];

  test('rows move, left/right call the port, up wraps', () async {
    final (c, port, shell) = await setUp();
    await press(shell, [NavKey.quickMenu, NavKey.right, NavKey.down]);
    await press(shell, [NavKey.left]);
    expect(c.read(quickMenuProvider), QuickRow.volume);
    expect(port.calls, ['b:0.55', 'v:0.35']);
    await press(shell, [NavKey.up, NavKey.up]);
    expect(c.read(quickMenuProvider), QuickRow.volume);
  });

  test('Y jumps to the profile, L and R switch between tabs', () async {
    final (c, _, shell) = await setUp();
    await press(shell, [NavKey.quickMenu, NavKey.y]);
    expect(c.read(quickMenuProvider), QuickRow.performance);
    expect(c.read(quickMenuStateProvider)!.tab, QuickMenuTab.performance);
    await press(shell, [NavKey.r]);
    expect(c.read(quickMenuStateProvider)!.tab, QuickMenuTab.controls);
    expect(c.read(quickMenuProvider), QuickRow.brightness);
    await press(shell, [NavKey.r]);
    expect(c.read(quickMenuStateProvider)!.tab, QuickMenuTab.graphics);
    expect(c.read(quickMenuProvider), QuickRow.scalingFilter);
    await press(shell, [NavKey.r]);
    expect(c.read(quickMenuStateProvider)!.tab, QuickMenuTab.performance);
    expect(c.read(quickMenuProvider), QuickRow.performance);
    await press(shell, [NavKey.l]);
    expect(c.read(quickMenuStateProvider)!.tab, QuickMenuTab.graphics);
    await press(shell, [NavKey.l]);
    expect(c.read(quickMenuStateProvider)!.tab, QuickMenuTab.controls);
    await press(shell, [NavKey.l]);
    expect(c.read(quickMenuStateProvider)!.tab, QuickMenuTab.performance);
    expect(c.read(quickMenuProvider), QuickRow.performance);
    await press(shell, [NavKey.down, NavKey.down, NavKey.y]);
    expect(c.read(quickMenuProvider), QuickRow.performance);
  });

  test('advanced rows are hidden closed in quickLines', () {
    const settings = QuickSettings(
      brightness: 0.5,
      volume: 0.4,
      profiles: ['low-power', 'balanced', 'performance'],
      profile: 'balanced',
      tdp: TdpRange(min: 4, max: 30, current: 15),
    );
    const machine = QuickMachine(
      settings: settings,
      perf: PerfMenuState(
        display: DisplayPerfState(
          fpsLimit: 0,
          scalingFilter: ScalingFilter.linear,
        ),
        overlayAvailable: true,
      ),
    );
    final closed = quickLines(machine, advancedOpen: false);
    expect(closed.expand((line) => line), isNot(contains(QuickRow.tdp)));
    expect(closed.last, [QuickRow.advanced]);

    final open = quickLines(machine, advancedOpen: true);
    expect(open.expand((line) => line), contains(QuickRow.tdp));
    expect(open.expand((line) => line), contains(QuickRow.scalingFilter));

    final perf = quickPerformanceLines(machine);
    expect(perf, [
      [QuickRow.performance],
      [QuickRow.tdp],
      [QuickRow.fpsLimit],
    ]);
  });

  test('hidden rows are absent, blocked rows stay with a reason', () {
    const radios = ConnectivityStatus(wifi: true);
    const settings = QuickSettings(volume: .4, profiles: ['balanced']);
    const perf = PerfMenuState(overlayAvailable: true);
    const machine = QuickMachine(
      settings: settings,
      perf: perf,
      radios: radios,
    );
    final lines = quickLines(machine, advancedOpen: true);
    expect(lines, [
      [QuickRow.volume],
      [QuickRow.wifi, QuickRow.airplane],
      [QuickRow.performance],
      [QuickRow.overlay],
    ]);
    // Present, but unreadable for now.
    for (final row in [QuickRow.performance, QuickRow.overlay]) {
      expect(rowBlockedReason(row, settings, perf), isNotNull);
      expect(machine.enabled(row), isFalse);
    }
    expect(quickLines(const QuickMachine(), advancedOpen: false), isEmpty);
  });

  test('sharpness only exists with FSR or NIS', () {
    for (final filter in ScalingFilter.values) {
      expect(
        QuickMachine(
          perf: PerfMenuState(
            display: DisplayPerfState(scalingFilter: filter, sharpness: 3),
          ),
        ).available(QuickRow.sharpness),
        filter == ScalingFilter.fsr || filter == ScalingFilter.nis,
      );
    }
  });

  test('moved keeps the column across tile rows and clamps cleanly', () {
    const lines = <List<QuickItem>>[
      [QuickRow.brightness],
      [QuickRow.wifi, QuickRow.bluetooth, QuickRow.airplane],
      [QuickRow.touchpad, QuickRow.gyroscope],
      [QuickRow.performance],
    ];

    // Column 1 -> column 1 between radios and sensors.
    var s = const QuickMenuState(selected: QuickRow.bluetooth);
    s = s.moved(1, lines);
    expect(s.selected, QuickRow.gyroscope);
    s = s.moved(-1, lines);
    expect(s.selected, QuickRow.bluetooth);

    // Column 2 clamped to column 1 on the shorter sensor row.
    s = const QuickMenuState(selected: QuickRow.airplane).moved(1, lines);
    expect(s.selected, QuickRow.gyroscope);

    // Clamped to 0 when entering a single-item row.
    s = s.moved(1, lines);
    expect(s.selected, QuickRow.performance);

    // Wraps from last line to first and vice versa.
    expect(s.moved(1, lines).selected, QuickRow.brightness);
    expect(
      const QuickMenuState().moved(-1, lines).selected,
      QuickRow.performance,
    );
  });

  test('the radio line: left/right move between tiles, A toggles', () async {
    final radios = _Radios();
    final (c, _, shell) = await setUp(radios: radios);
    await press(shell, [NavKey.quickMenu, NavKey.down, NavKey.down]);
    expect(c.read(quickMenuProvider), QuickRow.wifi);
    await press(shell, [NavKey.right, NavKey.a]);
    expect(c.read(quickMenuProvider), QuickRow.bluetooth);
    expect(radios.calls, ['bt:false']);
    await press(shell, [NavKey.right, NavKey.right]);
    expect(c.read(quickMenuProvider), QuickRow.airplane);
    expect(radios.calls, ['bt:false']);
    await press(shell, [NavKey.down]);
    expect(c.read(quickMenuProvider), QuickRow.brightness);
  });

  test('enabling airplane mode requires a second A within 4 s', () async {
    var now = Duration.zero;
    final radios = _Radios();
    final (c, _, shell) = await setUp(radios: radios, clock: () => now);
    await press(shell, [
      NavKey.quickMenu,
      NavKey.down,
      NavKey.down,
      NavKey.right,
      NavKey.right,
    ]);
    expect(c.read(quickMenuProvider), QuickRow.airplane);

    // 1st press arms confirmation and shows toast.
    await press(shell, [NavKey.a]);
    expect(radios.calls, isEmpty);
    expect(
      c.read(toastProvider)?.message,
      'Press A again to enable Airplane mode (turns off Bluetooth)',
    );

    // 2nd press within 4 s enables airplane mode.
    now = const Duration(seconds: 3);
    await press(shell, [NavKey.a]);
    expect(radios.calls, ['air:true']);
  });

  test('airplane mode confirmation expires after 4 s', () async {
    var now = Duration.zero;
    final radios = _Radios();
    final (c, _, shell) = await setUp(radios: radios, clock: () => now);
    await press(shell, [
      NavKey.quickMenu,
      NavKey.down,
      NavKey.down,
      NavKey.right,
      NavKey.right,
    ]);
    await press(shell, [NavKey.a]);
    expect(radios.calls, isEmpty);

    now = const Duration(seconds: 4);
    await press(shell, [NavKey.a]);
    expect(radios.calls, isEmpty);

    now = const Duration(seconds: 5);
    await press(shell, [NavKey.a]);
    expect(radios.calls, ['air:true']);
  });

  test('leaving airplane tile or closing menu disarms confirmation', () async {
    final radios = _Radios();
    final (c, _, shell) = await setUp(radios: radios);
    await press(shell, [
      NavKey.quickMenu,
      NavKey.down,
      NavKey.down,
      NavKey.right,
      NavKey.right,
      NavKey.a,
    ]);
    expect(radios.calls, isEmpty);

    // Leave and come back: must re-arm.
    await press(shell, [NavKey.left, NavKey.right, NavKey.a]);
    expect(radios.calls, isEmpty);

    // Close and reopen: must re-arm.
    await press(shell, [NavKey.b, NavKey.quickMenu, NavKey.a]);
    expect(radios.calls, isEmpty);

    // Immediate second press on the tile confirms.
    await press(shell, [NavKey.a]);
    expect(radios.calls, ['air:true']);
  });

  test(
    'disabling airplane mode applies immediately without confirmation',
    () async {
      final radios = _Radios()
        ..status = const ConnectivityStatus(wifi: false, bluetooth: false);
      final (c, _, shell) = await setUp(radios: radios);
      await press(shell, [
        NavKey.quickMenu,
        NavKey.down,
        NavKey.down,
        NavKey.right,
        NavKey.right,
        NavKey.a,
      ]);
      expect(c.read(quickMenuProvider), QuickRow.airplane);
      expect(radios.calls, ['air:false']);
    },
  );

  test('reopening lands on the last row, if it is still there', () async {
    final (c, _, shell) = await setUp();
    // Controls row is remembered across close/reopen.
    await press(shell, [NavKey.quickMenu, NavKey.down]);
    expect(c.read(quickMenuProvider), QuickRow.volume);
    await press(shell, [NavKey.b, NavKey.quickMenu]);
    expect(c.read(quickMenuStateProvider)!.tab, QuickMenuTab.controls);
    expect(c.read(quickMenuProvider), QuickRow.volume);

    // Performance row is not in the controls tab, so reopening falls back.
    await press(shell, [NavKey.y, NavKey.down]);
    expect(c.read(quickMenuProvider), QuickRow.tdp);
    await press(shell, [NavKey.b, NavKey.quickMenu]);
    expect(c.read(quickMenuStateProvider)!.tab, QuickMenuTab.controls);
    expect(c.read(quickMenuProvider), QuickRow.brightness);
  });

  test('over a retained session: the default profile, no window', () async {
    final ctrl = _Running(retained: true);
    final (c, _, shell) = await setUp(controller: ctrl);
    addTearDown(ctrl.dispose);
    await press(shell, [NavKey.quickMenu, ...toFps, NavKey.right]);
    expect(ctrl.opens, 0);
    expect(c.read(perfMenuProvider).hasGame, isFalse);
    final profiles = await c.read(perfProfilesProvider.future);
    expect(profiles.global.fpsLimit, 30);
    expect(profiles.apps, isEmpty);
  });

  test('Y during a launch opens the profile once the game runs', () async {
    final ctrl = _Running()..to(LifecycleState.starting);
    final (c, _, shell) = await setUp(controller: ctrl);
    addTearDown(ctrl.dispose);
    await press(shell, [NavKey.y]);
    expect(c.read(launchProfileLatchProvider), 'steam:1');
    expect(c.read(modalProvider), isNull);
    ctrl.to(LifecycleState.running);
    await pumpEventQueue();
    expect(c.read(launchProfileLatchProvider), isNull);
    expect(c.read(quickMenuProvider), QuickRow.performance);
    expect(ctrl.opens, 1);
  });

  for (final end in [
    LifecycleState.failed,
    LifecycleState.stopping,
    LifecycleState.stopped,
  ]) {
    test('the Y request is dropped when the launch ends ${end.name}', () async {
      final ctrl = _Running()..to(LifecycleState.starting);
      final (c, _, shell) = await setUp(controller: ctrl);
      addTearDown(ctrl.dispose);
      await press(shell, [NavKey.y]);
      ctrl.to(end);
      await pumpEventQueue();
      expect(c.read(launchProfileLatchProvider), isNull);
      ctrl.to(LifecycleState.running);
      await pumpEventQueue();
      expect(ctrl.opens, 0);
    });
  }

  test('Y over a running game is left to the game', () async {
    final ctrl = _Running();
    final (c, _, shell) = await setUp(controller: ctrl);
    addTearDown(ctrl.dispose);
    await press(shell, [NavKey.y]);
    expect(c.read(launchProfileLatchProvider), isNull);
    expect(c.read(modalProvider), isNull);
  });

  test('the profile section adjusts and records the default profile', () async {
    final (c, port, shell) = await setUp(
      display: _Display(ScalingFilter.nearest),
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
    // Performance tab: mode, tdp, fps, gpu.
    await press(shell, [NavKey.quickMenu, NavKey.y, NavKey.right]);
    await press(shell, [NavKey.down, NavKey.right]); // tdp
    await press(shell, [NavKey.down, NavKey.right]); // fps
    await press(shell, [NavKey.down, NavKey.right]); // gpu
    // Graphics tab: filter, sharpness, stats.
    await press(shell, [NavKey.l, NavKey.right]); // filter (nearest -> fsr)
    await press(shell, [NavKey.down, NavKey.right]); // sharpness
    await press(shell, [NavKey.down, NavKey.right]); // stats
    expect(overlay.calls, ['fps']);
    expect(display.calls, ['fps:30', 'filter:fsr', 'sharp:6']);
    expect(port.calls, ['p:performance', 't:16', 'g:800']);
    final global = (await c.read(perfProfilesProvider.future)).global;
    expect(global.fpsLimit, 30);
    expect(global.performanceProfile, 'performance');
    expect(global.tdpWatts, 16);
    expect(global.gpuClockMhz, 800);
    expect(global.scalingFilter, ScalingFilter.fsr);
    expect(global.sharpness, 6);
    expect(global.perfOverlayLevel, PerfOverlayLevel.fps);
  });

  test(
    'on a game, settings go to its profile; X resets to the global',
    () async {
      final ctrl = _Running();
      final (c, _, shell) = await setUp(controller: ctrl);
      addTearDown(ctrl.dispose);
      shell.navigate(NavKey.quickMenu);
      await pumpEventQueue();
      shell.navigate(NavKey.y);
      shell.navigate(NavKey.down); // TDP
      shell.navigate(NavKey.down); // FPS limit
      shell.navigate(NavKey.right);
      await pumpEventQueue();
      var profiles = await c.read(perfProfilesProvider.future);
      expect(profiles.apps['steam:1']?.fpsLimit, 30);
      expect(profiles.global.fpsLimit, isNull);
      expect(c.read(perfMenuProvider).hasOverride, isTrue);
      shell.navigate(NavKey.x);
      await pumpEventQueue();
      profiles = await c.read(perfProfilesProvider.future);
      expect(profiles.apps, isEmpty);
      expect(c.read(perfMenuProvider).hasOverride, isFalse);
    },
  );

  test('rapid presses lose no step and record the last value', () async {
    final (c, port, shell) = await setUp(display: _Display());
    final display = c.read(displayPerfPortProvider) as _Display;
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    shell.navigate(NavKey.y);
    shell.navigate(NavKey.down); // TDP
    for (var i = 0; i < 3; i++) {
      shell.navigate(NavKey.right);
    }
    shell.navigate(NavKey.down); // FPS limit
    for (var i = 0; i < 3; i++) {
      shell.navigate(NavKey.right);
    }
    await pumpEventQueue();
    expect(display.calls, ['fps:30', 'fps:40', 'fps:45']);
    expect(port.calls, ['t:16', 't:17', 't:18']);
    final global = (await c.read(perfProfilesProvider.future)).global;
    expect(global.fpsLimit, 45);
    expect(global.tdpWatts, 18);
  });

  test('the frame limit only offers what the screen holds exactly', () async {
    // 45 was saved before: it is no longer offered, but still a start.
    final display = _Display(ScalingFilter.linear, 45, const [60, 144]);
    final (_, _, shell) = await setUp(display: display);
    await press(shell, [NavKey.quickMenu, ...toFps]);
    await press(shell, List.filled(5, NavKey.right));
    expect(display.calls, ['fps:48', 'fps:60', 'fps:72', 'fps:144']);
    display.calls.clear();
    await press(shell, List.filled(6, NavKey.left));
    expect(display.calls, ['fps:72', 'fps:60', 'fps:48', 'fps:30', 'fps:0']);
  });

  test('adjusting FPS limit syncs refresh rate on [60, 144] panel', () async {
    expect(
      PerfMenuNotifier.targetRefreshRateForFps(0, const [60, 144], 60),
      144,
    );
    expect(
      PerfMenuNotifier.targetRefreshRateForFps(0, const [60, 144], 0),
      144,
    );
    expect(
      PerfMenuNotifier.targetRefreshRateForFps(120, const [60, 144], 60),
      144,
    );
    expect(
      PerfMenuNotifier.targetRefreshRateForFps(72, const [60, 144], 60),
      144,
    );
    expect(
      PerfMenuNotifier.targetRefreshRateForFps(60, const [60, 144], 144),
      60,
    );

    final display = _Display(ScalingFilter.linear, 60, const [60, 144], 60);
    final (c, _, shell) = await setUp(
      display: display,
      autoHomePowerSave: false,
    );
    await press(shell, [NavKey.quickMenu, ...toFps, NavKey.right]);
    expect(display.calls, ['fps:72']);
    expect(display.refreshCalls, [144]);
    var global = (await c.read(perfProfilesProvider.future)).global;
    expect(global.fpsLimit, 72);
    expect(global.refreshRate, 144);

    // Dropping to 60 FPS lowers refresh rate back to 60 Hz.
    display.calls.clear();
    display.refreshCalls.clear();
    await press(shell, [NavKey.left]);
    expect(display.calls, ['fps:60']);
    expect(display.refreshCalls, [60]);

    // Going down through 48 (144 Hz) and 30 (60 Hz) to 0 (Unlimited, 144 Hz).
    display.calls.clear();
    display.refreshCalls.clear();
    await press(shell, [NavKey.left, NavKey.left, NavKey.left]);
    expect(display.calls, ['fps:48', 'fps:30', 'fps:0']);
    expect(display.refreshCalls, [144, 60, 144]);
    global = (await c.read(perfProfilesProvider.future)).global;
    expect(global.fpsLimit, 0);
    expect(global.refreshRate, 144);
  });

  test('adjusting the TDP switches to the custom profile first', () async {
    final (c, port, shell) = await setUp(
      port: _Port(custom: true),
      autoHomePowerSave: false,
    );
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    await press(shell, [NavKey.y, NavKey.down]);
    expect(c.read(quickMenuProvider), QuickRow.tdp);
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    expect(port.calls, ['p:custom', 't:16']);
    final global = (await c.read(perfProfilesProvider.future)).global;
    expect(global.performanceProfile, 'custom');
    expect(global.tdpWatts, 16);
  });

  test('a TDP that never appears: toast, previous profile back', () async {
    final (c, port, shell) = await setUp(
      port: _Port(custom: true, tdpNeverAppears: true),
      autoHomePowerSave: false,
    );
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    await press(shell, [NavKey.y, NavKey.down]);
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    expect(port.calls, ['p:custom', 'p:balanced']);
    expect(c.read(toastProvider)?.severity, ToastSeverity.error);
    expect((await c.read(perfProfilesProvider.future)).global.isEmpty, isTrue);
  });

  test('manual TDP tweak on Home overrides home power-save', () async {
    final (c, port, shell) = await setUp(port: _Port(custom: true));
    await pumpEventQueue();
    final applier = c.read(perfProfileApplierProvider);
    expect(applier.isHomePowerSave, isTrue);
    expect(port.calls, ['p:custom', 't:8']);

    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    await press(shell, [NavKey.y, NavKey.down]);
    expect(c.read(quickMenuProvider), QuickRow.tdp);
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    expect(port.calls.last, 't:9');

    // Le réglage fait à la main n'est pas repris en quittant l'accueil.
    port.calls.clear();
    await applier.restore();
    expect(port.calls, isEmpty);
  });

  test('a failing display write becomes a toast', () async {
    final display = _FailingDisplay();
    final (c, _, shell) = await setUp(display: display);
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    shell.navigate(NavKey.y);
    shell.navigate(NavKey.down); // TDP
    shell.navigate(NavKey.down); // FPS limit
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    expect(c.read(toastProvider)?.severity, ToastSeverity.error);
    expect(c.read(toastProvider)?.message, contains('no x11'));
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

  test(
    'CPU boost, SMT, CPU cores and help bubble work in Performance',
    () async {
      final port = _Port(
        cpuBoost: true,
        smtEnabled: true,
        cpuCores: const CpuCoresRange(min: 2, max: 16, current: 16),
      );
      final (c, _, shell) = await setUp(port: port);
      shell.navigate(NavKey.quickMenu);
      await pumpEventQueue();

      // Toggle CPU boost with A and open/close help with + / B.
      c
          .read(modalProvider.notifier)
          .show(
            const QuickMenuState(
              tab: QuickMenuTab.performance,
              selected: QuickRow.cpuBoost,
            ),
          );
      shell.navigate(NavKey.plus);
      expect(c.read(quickMenuStateProvider)?.help?.title, 'CPU boost');
      shell.navigate(NavKey.b);
      expect(c.read(quickMenuStateProvider)?.help, isNull);
      expect(c.read(quickMenuStateProvider)?.selected, QuickRow.cpuBoost);

      shell.navigate(NavKey.a);
      await pumpEventQueue();
      expect(port.calls, contains('boost:false'));
      expect(c.read(quickSettingsProvider).cpuBoost, isFalse);

      // Toggle SMT with left/right.
      c
          .read(modalProvider.notifier)
          .show(
            const QuickMenuState(
              tab: QuickMenuTab.performance,
              selected: QuickRow.smt,
            ),
          );
      shell.navigate(NavKey.right);
      await pumpEventQueue();
      expect(port.calls, contains('smt:false'));
      expect(c.read(quickSettingsProvider).smtEnabled, isFalse);

      // Step CPU cores down (SMT is now off -> step of 1).
      c
          .read(modalProvider.notifier)
          .show(
            const QuickMenuState(
              tab: QuickMenuTab.performance,
              selected: QuickRow.cpuCores,
            ),
          );
      shell.navigate(NavKey.left);
      await pumpEventQueue();
      expect(port.calls, contains('cores:15'));
      expect(c.read(quickSettingsProvider).cpuCores?.current, 15);
    },
  );

  test('TDP is promoted directly under Performance in custom mode', () {
    const customSettings = QuickSettings(
      profiles: ['balanced', 'custom'],
      profile: 'custom',
      tdp: TdpRange(min: 5, max: 30, current: 18),
      gpuClock: GpuClockRange(min: 800, max: 2700, current: 1500, manual: true),
    );
    final linesSimple = quickLines(
      const QuickMachine(settings: customSettings),
      advancedOpen: false,
    );
    expect(linesSimple, [
      [QuickRow.performance],
      [QuickRow.tdp],
      [QuickRow.advanced],
    ]);

    final balancedSettings = customSettings.copyWith(profile: 'balanced');
    final linesBalanced = quickLines(
      QuickMachine(settings: balancedSettings),
      advancedOpen: false,
    );
    expect(linesBalanced, [
      [QuickRow.performance],
      [QuickRow.advanced],
    ]);
  });

  test('the gyro mode wraps around, saved and applied at once', () async {
    final pad = _Pad();
    final (c, _, shell) = await setUp(pad: pad);
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    c
        .read(modalProvider.notifier)
        .show(
          const QuickMenuState(
            tab: QuickMenuTab.performance,
            selected: QuickRow.gyroMode,
          ),
        );
    for (final (key, mode) in [
      (NavKey.left, GyroMode.asRightStick),
      (NavKey.right, GyroMode.off),
      (NavKey.right, GyroMode.native),
    ]) {
      shell.navigate(key);
      await pumpEventQueue();
      expect(c.read(controllerProfilesProvider).global.gyro?.mode, mode);
      expect(pad.gyros.last.mode, mode);
    }
  });

  test('a game inherits the global gyro until it changes it', () async {
    const global = GyroConfig(
      mode: GyroMode.asMouse,
      activation: GyroActivation.holdL1,
      sensitivityPercent: 150,
    );
    const game = CatalogApplicationAdapter(
      namespace: 'local',
      sourceId: 'prey',
      title: 'Prey',
      source: CatalogSource(kind: CatalogSourceKind.manual),
      launchSpec: ApplicationLaunchSpec(executable: 'prey'),
    );
    final (c, _, shell) = await setUp(pad: _Pad());
    final profiles = c.read(controllerProfilesProvider.notifier);
    await profiles.loaded();
    await profiles.setGlobalGyro(global);
    shell.openGameConfig(game: game);
    final nav = c.read(gameConfigNavProvider.notifier);
    GyroConfig? own() =>
        c.read(controllerProfilesProvider).forApp(game.id).gyro;

    nav.focusItem((i) => i is GameConfigGyroSensitivityItem);
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    expect(own(), global.copyWith(sensitivityPercent: 175));

    nav.focusItem((i) => i is GameConfigGyroInvertYItem);
    shell.navigate(NavKey.a);
    await pumpEventQueue();
    expect(own(), global.copyWith(sensitivityPercent: 175, invertY: true));

    shell.navigate(NavKey.y);
    await pumpEventQueue();
    expect(own(), isNull);
  });

  test('a graphics tab without rows acts on nothing', () async {
    final sounds = _Sounds();
    final (c, port, shell) = await setUp(
      sounds: sounds,
      display: _EmptyDisplay(),
      overlay: _NoOverlay(),
    );
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    // A row of the performance tab that has a help bubble.
    const start = QuickMenuState(
      tab: QuickMenuTab.performance,
      selected: QuickRow.tdp,
    );
    c.read(modalProvider.notifier).show(start);
    shell.navigate(NavKey.l);
    final empty = c.read(modalProvider);
    port.calls.clear();

    for (final key in [
      NavKey.up,
      NavKey.down,
      NavKey.left,
      NavKey.right,
      NavKey.a,
      NavKey.plus,
      NavKey.minus,
    ]) {
      sounds.played.clear();
      shell.navigate(key);
      await pumpEventQueue();
      expect(sounds.played, [SoundEffect.boundary], reason: key.name);
      expect(c.read(modalProvider), empty, reason: key.name);
    }
    expect(port.calls, isEmpty);

    shell.navigate(NavKey.r);
    expect(c.read(modalProvider), start);
  });

  group('what each key does', () {
    // Keys absent from a column do nothing, not even a sound.
    const close = 'closed !menuClose';
    const closeHelp = '-help !menuClose';
    const boundary = '!boundary';
    const help = QuickMenuState(help: HelpBubbleState('t', []));
    const controls = QuickMenuState();
    const graphics = QuickMenuState(
      tab: QuickMenuTab.graphics,
      selected: QuickSectionToggle.mako,
    );
    const performance = QuickMenuState(tab: QuickMenuTab.performance);
    final contexts = <String, (QuickMenuState, Map<NavKey, String>)>{
      'help bubble': (
        help,
        {
          NavKey.a: closeHelp,
          NavKey.b: closeHelp,
          NavKey.plus: closeHelp,
          NavKey.minus: closeHelp,
          NavKey.quickMenu: close,
        },
      ),
      'controls': (
        controls,
        {
          NavKey.up: 'volume !move',
          NavKey.down: 'volume !move',
          NavKey.left: '!move b:0.45',
          NavKey.right: '!move b:0.55',
          NavKey.x: boundary,
          NavKey.y: 'performance tab:performance !section',
          NavKey.l: 'performance tab:performance !section',
          NavKey.r: 'section:mako tab:graphics !section',
          NavKey.plus: boundary,
          NavKey.minus: boundary,
          NavKey.b: close,
          NavKey.quickMenu: close,
        },
      ),
      'graphics': (
        graphics,
        {
          NavKey.up: 'overlay !move',
          NavKey.down: 'pin:mako !move',
          NavKey.left: 'engine !section',
          NavKey.right: boundary,
          NavKey.a: 'engine !section',
          NavKey.x: boundary,
          NavKey.y: 'performance tab:performance !section',
          NavKey.l: 'brightness tab:controls !section',
          NavKey.r: 'performance tab:performance !section',
          NavKey.plus: '+help !menuOpen',
          NavKey.minus: '+help !menuOpen',
          NavKey.b: close,
          NavKey.quickMenu: close,
        },
      ),
      'graphics option': (
        graphics.at(const QuickPin(makoLoad)),
        {
          NavKey.up: 'section:mako !move',
          NavKey.down: 'pin:mako_output !move',
          NavKey.left: '!move',
          NavKey.right: '!move',
          NavKey.a: '!move',
          NavKey.x: boundary,
          NavKey.y: 'performance tab:performance !section',
          NavKey.l: 'brightness tab:controls !section',
          NavKey.r: 'performance tab:performance !section',
          NavKey.plus: '+help !menuOpen',
          NavKey.minus: '+help !menuOpen',
          NavKey.b: close,
          NavKey.quickMenu: close,
        },
      ),
      'graphics expert section': (
        graphics
            .at(QuickSectionToggle.graphicsExperts)
            .copyWith(expandedGraphics: QuickSubMenu.optiscaler),
        {
          NavKey.up: 'pin:optiscaler_show_fps !move',
          NavKey.down: 'scalingFilter !move',
          NavKey.left: boundary,
          NavKey.right: 'experts !section',
          NavKey.a: 'experts !section',
          NavKey.x: boundary,
          NavKey.y: 'performance tab:performance !section',
          NavKey.l: 'brightness tab:controls !section',
          NavKey.r: 'performance tab:performance !section',
          NavKey.plus: boundary,
          NavKey.minus: boundary,
          NavKey.b: close,
          NavKey.quickMenu: close,
        },
      ),
      'performance': (
        performance,
        {
          NavKey.up: 'fpsLimit !move',
          NavKey.down: 'performance !move',
          NavKey.left: boundary,
          NavKey.right: boundary,
          NavKey.a: boundary,
          NavKey.x: boundary,
          NavKey.y: 'performance !move',
          NavKey.l: 'section:mako tab:graphics !section',
          NavKey.r: 'tab:controls !section',
          NavKey.plus: boundary,
          NavKey.minus: boundary,
          NavKey.b: close,
          NavKey.quickMenu: close,
        },
      ),
    };

    for (final MapEntry(key: name, value: (start, expected))
        in contexts.entries) {
      test(name, () async {
        const keys = [
          NavKey.up,
          NavKey.down,
          NavKey.left,
          NavKey.right,
          NavKey.a,
          NavKey.b,
          NavKey.x,
          NavKey.y,
          NavKey.l,
          NavKey.r,
          NavKey.l2,
          NavKey.r2,
          NavKey.plus,
          NavKey.minus,
          NavKey.quickMenu,
        ];
        final actual = <NavKey, String>{};
        for (final key in keys) {
          final sounds = _Sounds();
          final (c, port, shell) = await setUp(
            sounds: sounds,
            allEngines: true,
          );
          shell.navigate(NavKey.quickMenu);
          await pumpEventQueue();
          c.read(modalProvider.notifier).show(start);
          sounds.played.clear();
          port.calls.clear();
          shell.navigate(key);
          await pumpEventQueue();
          final outcome = _outcome(start, c.read(modalProvider), [
            ...sounds.played,
            ...port.calls,
          ]);
          if (outcome.isNotEmpty) actual[key] = outcome;
        }
        expect(actual, expected);
      });
    }
  });

  test('Graphics tab groups MAKO and OptiScaler in exclusive accordions', () {
    expect(opti_mod.optiscalerUpscaler.advanced, isFalse);
    expect(opti_mod.optiscalerQuality.advanced, isFalse);
    expect(opti_mod.optiscalerSharpness.advanced, isFalse);
    expect(opti_mod.optiscalerShowFps.advanced, isFalse);

    expect(opti_mod.optiscalerFrameGen.advanced, isTrue);
    expect(opti_mod.optiscalerOutputScaling.advanced, isTrue);
    expect(opti_mod.optiscalerCas.advanced, isTrue);
    expect(opti_mod.optiscalerMipmapBias.advanced, isTrue);
    expect(opti_mod.optiscalerOverlay.advanced, isTrue);

    // Single engine detected: auto-opens OptiScaler even with default expanded.
    final collapsed = quickGraphicsLines(const {QuickSubMenu.optiscaler});
    expect(collapsed.first, [QuickSectionToggle.optiscaler]);
    expect(collapsed.last, [QuickSectionToggle.graphicsExperts]);
    expect(collapsed.length, 6); // header + 4 essentials + experts toggle

    final expanded = quickGraphicsLines(const {
      QuickSubMenu.optiscaler,
    }, expertsOpen: true);
    expect(expanded.length, 11); // header + 4 essentials + toggle + 5 experts

    // Both engines detected: only one accordion opens at a time.
    const both = {QuickSubMenu.mako, QuickSubMenu.optiscaler};
    final makoOpen = quickGraphicsLines(both);
    expect(makoOpen.first, [QuickSectionToggle.mako]);
    expect(makoOpen.last, [QuickSectionToggle.optiscaler]);
    expect(makoOpen.length, 6); // mako header + 4 mako options + opti header

    final optiOpen = quickGraphicsLines(
      both,
      expanded: QuickSubMenu.optiscaler,
    );
    expect(optiOpen.first, [QuickSectionToggle.mako]);
    expect(optiOpen[1], [QuickSectionToggle.optiscaler]);
    expect(optiOpen.last, [QuickSectionToggle.graphicsExperts]);
    expect(optiOpen.length, 7); // mako header + opti header + 4 + experts

    final allClosed = quickGraphicsLines(both, expanded: null);
    expect(allClosed, [
      [QuickSectionToggle.mako],
      [QuickSectionToggle.optiscaler],
    ]);
  });
}
