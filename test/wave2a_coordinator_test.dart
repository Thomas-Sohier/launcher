// Unit tests for Wave 2A: unified hardware/perf coordinator, real system
// value on error, no silent failures, hotplug rumble, Bluetooth routing,
// and CPU affinity vs enhancement wrapper ordering.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/game_config_input.dart';
import 'package:switch_launcher/src/app/shell/input/quick_menu_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/domain/rumble_intensity.dart';
import 'package:switch_launcher/src/features/audio/application/audio_route_port.dart';
import 'package:switch_launcher/src/features/bluetooth/application/bluetooth_actions.dart';
import 'package:switch_launcher/src/features/bluetooth/application/bluetooth_port.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/cpu_affinity/cpu_topology_service.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/led/application/led_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/epp_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_applier.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/rumble/application/linux_evdev_rumble.dart';
import 'package:switch_launcher/src/features/rumble/application/rumble_port.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';
import 'package:switch_launcher/src/providers/bluetooth_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/connectivity_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/epp_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/led_providers.dart';
import 'package:switch_launcher/src/providers/level_osd_provider.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/providers/rumble_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/level_osd.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

import 'support/lifecycle_fakes.dart';

class _Config extends ConfigNotifier {
  _Config(this.initial);

  final Settings initial;

  @override
  Future<LauncherConfig> build() async =>
      LauncherConfig(settings: initial, sections: const []);

  @override
  Future<void> saveSettings(Settings settings) async {
    state = AsyncData(LauncherConfig(settings: settings, sections: const []));
  }
}

class _MemoryPerfStore implements PerfProfileStore {
  _MemoryPerfStore([this.profiles = PerfProfiles.empty]);

  PerfProfiles profiles;

  @override
  Future<PerfProfiles> read() async => profiles;

  @override
  Future<void> write(PerfProfiles next) async {
    profiles = next;
  }
}

class _FakeDisplay implements DisplayPerfPort {
  _FakeDisplay(this.log);

  final List<String> log;
  int? fpsLimit = 0;
  int? refreshRate = 144;
  int? sharpness = 5;
  List<int> screenRates = const [60, 120, 144];
  bool failRefreshRate = false;
  bool failFpsLimit = false;

  @override
  Future<DisplayPerfState> read() async => DisplayPerfState(
    fpsLimit: fpsLimit,
    refreshRate: refreshRate,
    scalingFilter: ScalingFilter.linear,
    sharpness: sharpness,
    screenRates: screenRates,
  );

  @override
  Future<int?> readActiveRate() async => refreshRate;

  @override
  Future<void> setFpsLimit(int fps) async {
    if (failFpsLimit) {
      throw const DisplayPerfException(DisplayPerfSetting.fpsLimit, 'no x11');
    }
    fpsLimit = fps;
    log.add('fps:$fps');
  }

  @override
  Future<void> setRefreshRate(int hz) async {
    if (failRefreshRate) {
      throw const DisplayPerfException(
        DisplayPerfSetting.refreshRate,
        'hz refused',
      );
    }
    refreshRate = hz;
    log.add('hz:$hz');
  }

  @override
  Future<void> setScalingMode(ScalingMode mode) async =>
      log.add('mode:${mode.name}');

  @override
  Future<void> setScalingFilter(ScalingFilter filter) async =>
      log.add('filter:${filter.name}');

  @override
  Future<void> setSharpness(int level) async {
    sharpness = level;
    log.add('sharp:$level');
  }

  @override
  Future<void> setAllowTearing({required bool allow}) async =>
      log.add('tearing:$allow');

  @override
  Future<void> setVrs(VrsMode mode) async => log.add('vrs:${mode.name}');

  @override
  Future<void> dispose() async {}
}

class _FakeQuick implements QuickSettingsPort {
  _FakeQuick(this.log);

  final List<String> log;
  String profile = 'balanced';
  TdpRange? tdp = const TdpRange(min: 4, max: 30, current: 15);
  GpuClockRange? gpuClock = const GpuClockRange(
    min: 800,
    max: 2200,
    current: 1200,
    manual: true,
  );
  double volume = 0.5;
  double brightness = 0.5;
  bool failVolume = false;
  bool failBrightness = false;
  double volumeAfterError = 0.35;
  double brightnessAfterError = 0.25;

  @override
  Future<QuickSettings> read() async => QuickSettings(
    brightness: brightness,
    volume: volume,
    profiles: const ['low-power', 'balanced', 'performance', 'custom'],
    profile: profile,
    tdp: profile == 'custom' ? tdp : null,
    gpuClock: gpuClock,
  );

  @override
  Future<double?> readBrightness() async => brightness;

  @override
  Future<TdpRange?> readTdp() async => profile == 'custom' ? tdp : null;

  @override
  Future<void> setBrightness(double value) async {
    if (failBrightness) {
      brightness = brightnessAfterError;
      throw const QuickSettingsException(QuickSetting.brightness, 'denied');
    }
    brightness = value;
    log.add('bright:$value');
  }

  @override
  Future<void> setVolume(double value) async {
    if (failVolume) {
      volume = volumeAfterError;
      throw const QuickSettingsException(QuickSetting.volume, 'no sink');
    }
    volume = value;
    log.add('vol:$value');
  }

  @override
  Future<void> setVolumeMuted({required bool muted}) async {
    if (failVolume) {
      throw const QuickSettingsException(QuickSetting.volume, 'no sink');
    }
    log.add('mute:$muted');
  }

  @override
  Future<void> setPerformanceProfile(String id) async {
    profile = id;
    log.add('profile:$id');
  }

  @override
  Future<void> setTdp(int watts) async {
    tdp = tdp?.withCurrent(watts);
    log.add('tdp:$watts');
  }

  @override
  Future<void> setGpuClock(int? mhz) async {
    gpuClock = mhz == null
        ? gpuClock?.stepped(-99)
        : GpuClockRange(min: 800, max: 2200, current: mhz, manual: true);
    log.add('gpu:${mhz ?? 'auto'}');
  }

  @override
  Future<void> setCpuBoost({required bool enabled}) async =>
      log.add('boost:$enabled');

  @override
  Future<void> setSmt({required bool enabled}) async => log.add('smt:$enabled');

  @override
  Future<void> setCpuCores(int count) async => log.add('cores:$count');

  @override
  Future<void> dispose() async {}
}

class _FakeOverlay implements PerfOverlayPort {
  const _FakeOverlay();

  @override
  bool get isAvailable => false;

  @override
  Future<PerfOverlayLevel?> read() async => null;

  @override
  Future<void> set(PerfOverlayLevel level) async {}
}

class _FakeEpp implements EppPort {
  _FakeEpp({required this.current, this.afterError});

  String? current;
  String? afterError;
  bool failWrite = false;

  @override
  bool isAvailable() => true;

  @override
  Future<List<String>> availablePreferences() async => const [
    'power',
    'balance_power',
    'performance',
  ];

  @override
  Future<String?> read() async => current;

  @override
  Future<void> setPreference(String pref) async {
    if (failWrite) {
      current = afterError;
      throw const EppException('refused');
    }
    current = pref;
  }

  @override
  Future<void> dispose() async {}
}

class _FakeAudioRoute implements AudioRoutePort {
  _FakeAudioRoute(this.routes, {this.afterErrorId});

  List<AudioRoute> routes;
  String? afterErrorId;
  bool failWrite = false;

  @override
  Future<List<AudioRoute>> listRoutes() async => routes;

  @override
  Future<void> setDefault(String id) async {
    if (failWrite) {
      routes = [
        for (final r in routes)
          AudioRoute(id: r.id, name: r.name, isDefault: r.id == afterErrorId),
      ];
      throw const AudioRouteException('failed');
    }
    routes = [
      for (final r in routes)
        AudioRoute(id: r.id, name: r.name, isDefault: r.id == id),
    ];
  }
}

class _FakeRumble implements RumblePort {
  _FakeRumble({this.available = true});

  bool available;
  bool failWrite = false;
  final calls = <RumbleIntensity>[];

  @override
  bool isAvailable() => available;

  @override
  Future<RumbleIntensity?> read() async => RumbleIntensity.high;

  @override
  Future<void> setIntensity(RumbleIntensity intensity) async {
    calls.add(intensity);
    if (failWrite) throw const RumbleException('rumble denied');
  }

  @override
  Future<void> dispose() async {}
}

class _FakeLed implements LedPort {
  _FakeLed({this.failWrite = false});

  bool failWrite;

  @override
  bool get isSupported => true;

  @override
  Future<void> setOff() async {
    if (failWrite) throw const LedException('led denied');
  }

  @override
  Future<void> setColor(LedColor color, {int brightnessPercent = 100}) async {
    if (failWrite) throw const LedException('led denied');
  }

  @override
  Future<void> dispose() async {}
}

class _HotplugInput extends ManualInputService {
  final _devices = StreamController<List<InputDeviceInfo>>.broadcast();
  List<InputDeviceInfo> current = const [];

  @override
  Stream<List<InputDeviceInfo>> get onDevices => _devices.stream;

  @override
  List<InputDeviceInfo> get currentDevices => current;

  void emit(List<InputDeviceInfo> next) {
    current = next;
    _devices.add(next);
  }

  @override
  Future<void> dispose() async {
    await _devices.close();
    await super.dispose();
  }
}

class _FakeConnectivity implements ConnectivityPort {
  _FakeConnectivity();

  bool bluetooth = false;
  int setBluetoothCalls = 0;

  @override
  Stream<ConnectivityStatus> watch() => const Stream.empty();

  @override
  Future<ConnectivityStatus> read() async =>
      ConnectivityStatus(wifi: true, bluetooth: bluetooth);

  @override
  Future<void> setWifi({required bool on}) async {}

  @override
  Future<void> setBluetooth({required bool on}) async {
    setBluetoothCalls++;
    bluetooth = on;
  }

  @override
  Future<void> setAirplaneMode({required bool on}) async {}
}

class _FakeBluetooth implements BluetoothPort {
  int setPoweredCalls = 0;

  @override
  Stream<BluetoothState> watch() => const Stream.empty();

  @override
  Future<void> setPowered({required bool powered}) async {
    setPoweredCalls++;
  }

  @override
  Future<void> startDiscovery() async {}

  @override
  Future<void> stopDiscovery() async {}

  @override
  Future<void> pairAndConnect(String address) async {}

  @override
  Future<void> connect(String address) async {}

  @override
  Future<void> disconnect(String address) async {}

  @override
  Future<void> remove(String address) async {}

  @override
  Future<void> dispose() async {}
}

class _FakeEnhancementPort implements EnhancementPort {
  _FakeEnhancementPort(this.system);

  @override
  final Enhancement system;
  bool failUpdate = false;
  final updates = <EnhancementValues>[];

  @override
  Future<EnhancementStatus> status() async => EnhancementStatus.detected;

  @override
  Future<EnhancementStatus> statusOf(EnhancementOption option) async =>
      EnhancementStatus.detected;

  @override
  Future<String?> obstacle(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  ) async => null;

  @override
  Future<ApplicationLaunchSpec> prepare(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  ) async => spec.copyWith(executable: 'mako-launch');

  @override
  Future<void> update(EnhancementValues values) async {
    if (failUpdate) {
      throw const EnhancementException('mako.toml write failed');
    }
    updates.add(values);
  }
}

class _NoopRoutes implements ShellRoutes {
  @override
  void openSettings() {}
  @override
  void leaveSettings() {}
  @override
  void openControllers() {}
  @override
  void leaveControllers() {}
  @override
  void openGameConfig({required CatalogApplication game}) {}
  @override
  void expandGameConfig() {}
  @override
  void leaveGameConfig() {}
}

class _RunningController extends AppController {
  _RunningController(this.appId, this.title)
    : super(
        compositor: NoopCompositor(),
        process: NoProcessPort(),
        pausedStore: MemoryPausedSessionStore(),
        options: const LifecycleOptions(
          launchTimeout: Duration(milliseconds: 10),
          closeTimeout: Duration(milliseconds: 10),
        ),
      );

  final String appId;
  final String title;

  @override
  bool get hasActive => true;

  @override
  GuideSessionState get guideState => GuideSessionState.closed;

  @override
  LifecycleSnapshot get snapshot => FollowedSession(
    state: LifecycleState.running,
    applicationId: appId,
    title: title,
  );
}

CatalogApplication _game(String id, ApplicationLaunchSpec spec) =>
    CatalogApplicationAdapter(
      namespace: 'local',
      sourceId: id,
      title: id,
      source: const CatalogSource(kind: CatalogSourceKind.pcGame),
      launchSpec: spec,
    );

void main() {
  group('PerfProfileApplier wave 2A', () {
    test('serialize is re-entrant and orders concurrent callers', () async {
      final log = <String>[];
      final applier = PerfProfileApplier(
        profiles: () async => PerfProfiles.empty,
        display: _FakeDisplay(log),
        quick: _FakeQuick(log),
        overlay: const _FakeOverlay(),
        delay: (_) async {},
      );
      final gate = Completer<void>();

      final first = applier.serialize(() async {
        log.add('first:start');
        // Nested begin must not deadlock on the same zone.
        await applier.begin('game:1');
        await gate.future;
        log.add('first:end');
      });
      final second = applier.serialize(() async {
        log.add('second');
      });

      await pumpEventQueue();
      expect(log, ['first:start']);
      gate.complete();
      await Future.wait([first, second]);
      expect(log, ['first:start', 'first:end', 'second']);
    });

    test('readBaseline preserves manual gpuClockMhz on restore', () async {
      final log = <String>[];
      final quick = _FakeQuick(log)
        ..gpuClock = const GpuClockRange(
          min: 800,
          max: 2200,
          current: 1600,
          manual: true,
        );
      final applier = PerfProfileApplier(
        profiles: () async => const PerfProfiles(
          apps: {'g1': GamePerfProfile(gpuClockMhz: 1000)},
        ),
        display: _FakeDisplay(log),
        quick: quick,
        overlay: const _FakeOverlay(),
        delay: (_) async {},
      );

      await applier.apply('g1');
      expect(log, ['gpu:1000']);
      log.clear();

      await applier.restore();
      expect(log, ['gpu:1600']);
    });

    test(
      'addMutatedListener supports multiple listeners, disposal, and skips no-op early returns',
      () async {
        final log = <String>[];
        var notificationsA = 0;
        var notificationsB = 0;
        final applier = PerfProfileApplier(
          profiles: () async =>
              const PerfProfiles(apps: {'g1': GamePerfProfile(sharpness: 8)}),
          display: _FakeDisplay(log),
          quick: _FakeQuick(log),
          overlay: const _FakeOverlay(),
          delay: (_) async {},
        );
        final removeA = applier.addMutatedListener(() => notificationsA++);
        applier.addMutatedListener(() => notificationsB++);

        await applier.apply('g1');
        expect(notificationsA, 1);
        expect(notificationsB, 1);

        // Same app already applied: no-op.
        await applier.apply('g1');
        expect(notificationsA, 1);
        expect(notificationsB, 1);

        await applier.reapply('g1', fields: {PerfField.sharpness});
        expect(notificationsA, 2);
        expect(notificationsB, 2);

        removeA();

        await applier.restore();
        expect(notificationsA, 2);
        expect(notificationsB, 3);

        // Already neutral: no-op.
        await applier.restore();
        expect(notificationsA, 2);
        expect(notificationsB, 3);

        await applier.applyHomeField(PerfField.tdpWatts, 12);
        expect(notificationsA, 2);
        expect(notificationsB, 4);
        expect(log, containsAll(['profile:custom', 'tdp:12']));
      },
    );
  });

  group('PerfMenuNotifier wave 2A', () {
    test(
      'fpsLimit partial failure re-reads real display state and rethrows',
      () async {
        final log = <String>[];
        final display = _FakeDisplay(log)
          ..fpsLimit = 60
          ..refreshRate = 60
          ..failRefreshRate = true;
        final container = ProviderContainer(
          overrides: [
            displayPerfPortProvider.overrideWithValue(display),
            perfOverlayPortProvider.overrideWithValue(const _FakeOverlay()),
            perfProfileStoreProvider.overrideWithValue(_MemoryPerfStore()),
          ],
        );
        addTearDown(container.dispose);

        await container.read(perfMenuProvider.notifier).load();
        await expectLater(
          container
              .read(perfMenuProvider.notifier)
              .adjust(QuickRow.fpsLimit, -1),
          throwsA(isA<DisplayPerfException>()),
        );
        // Real hardware now has fpsLimit=48 (setFpsLimit succeeded) and 60 Hz.
        expect(container.read(perfMenuProvider).display.fpsLimit, 48);
        expect(container.read(perfMenuProvider).display.refreshRate, 60);
      },
    );

    test(
      'adjustOption rolls back saved profile and hasOverride on failure',
      () async {
        final port = _FakeEnhancementPort(mako);
        final container = ProviderContainer(
          overrides: [
            enhancementPortsProvider.overrideWithValue([port]),
            perfProfileStoreProvider.overrideWithValue(
              _MemoryPerfStore(
                const PerfProfiles(
                  global: GamePerfProfile(enhancements: {'mako': 'on'}),
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(perfProfilesProvider.future);
        await container
            .read(enhancementSessionProvider)
            .prepare(
              _game('prey', const ApplicationLaunchSpec(executable: 'p')),
            );
        final perf = container.read(perfMenuProvider.notifier);
        await perf.load(appId: 'local:prey', appTitle: 'Prey');

        port.failUpdate = true;
        await expectLater(
          perf.adjustOption(makoOutput, 1),
          throwsA(isA<EnhancementException>()),
        );

        final profiles = await container.read(perfProfilesProvider.future);
        expect(profiles.apps['local:prey'], isNull);
        expect(container.read(perfMenuProvider).hasOverride, isFalse);
      },
    );
  });

  group('QuickSettingsNotifier OSD wave 2A', () {
    test(
      'flashes re-read real volume/brightness on failure instead of optimistic',
      () async {
        final log = <String>[];
        final quick = _FakeQuick(log)
          ..volume = 0.5
          ..failVolume = true
          ..volumeAfterError = 0.35
          ..brightness = 0.6
          ..failBrightness = true
          ..brightnessAfterError = 0.25;
        final container = ProviderContainer(
          overrides: [
            quickSettingsPortProvider.overrideWithValue(quick),
            quickDelayProvider.overrideWithValue((_) async {}),
          ],
        );
        addTearDown(container.dispose);

        await container.read(quickSettingsProvider.notifier).load();
        await expectLater(
          container
              .read(quickSettingsProvider.notifier)
              .adjust(QuickRow.volume, 1),
          throwsA(isA<QuickSettingsException>()),
        );
        expect(
          container.read(levelOsdProvider),
          const LevelOsd(LevelKind.volume, 0.35),
        );

        await expectLater(
          container
              .read(quickSettingsProvider.notifier)
              .adjust(QuickRow.brightness, 1),
          throwsA(isA<QuickSettingsException>()),
        );
        expect(
          container.read(levelOsdProvider),
          const LevelOsd(LevelKind.brightness, 0.25),
        );
      },
    );
  });

  group('GameConfigInput wave 2A', () {
    test('Global change at Home applies live and reports failure', () async {
      final log = <String>[];
      final display = _FakeDisplay(log)..failFpsLimit = true;
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(() => _Config(const Settings())),
          displayPerfPortProvider.overrideWithValue(display),
          quickSettingsPortProvider.overrideWithValue(_FakeQuick(log)),
          perfOverlayPortProvider.overrideWithValue(const _FakeOverlay()),
          perfProfileStoreProvider.overrideWithValue(_MemoryPerfStore()),
          quickDelayProvider.overrideWithValue((_) async {}),
        ],
      );
      addTearDown(container.dispose);
      await container.read(configProvider.future);
      await container.read(perfProfilesProvider.future);

      final inputProvider = Provider(
        (ref) => GameConfigInput(ref, _NoopRoutes()),
      );
      final input = container.read(inputProvider);
      container.read(gameConfigNavProvider.notifier)
        ..openGlobal()
        ..focusItem(
          (i) => i is GameConfigPerfItem && i.field == PerfField.fpsLimit,
        );
      input.handle(NavKey.right);
      await pumpEventQueue();

      expect(container.read(toastProvider)?.severity, ToastSeverity.error);
    });

    test('Per-game change applies without restore+apply flicker', () async {
      final log = <String>[];
      final display = _FakeDisplay(log);
      final quick = _FakeQuick(log);
      final ctrl = _RunningController('local:prey', 'Prey');
      addTearDown(ctrl.dispose);
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(() => _Config(const Settings())),
          appControllerProvider.overrideWithValue(ctrl),
          displayPerfPortProvider.overrideWithValue(display),
          quickSettingsPortProvider.overrideWithValue(quick),
          perfOverlayPortProvider.overrideWithValue(const _FakeOverlay()),
          perfProfileStoreProvider.overrideWithValue(
            _MemoryPerfStore(
              const PerfProfiles(
                apps: {
                  'local:prey': GamePerfProfile(
                    fpsLimit: 60,
                    scalingFilter: ScalingFilter.fsr,
                    sharpness: 3,
                  ),
                },
              ),
            ),
          ),
          quickDelayProvider.overrideWithValue((_) async {}),
        ],
      );
      addTearDown(container.dispose);
      await container.read(configProvider.future);
      await container.read(perfProfilesProvider.future);

      await container.read(perfProfileApplierProvider).apply('local:prey');
      log.clear();

      final inputProvider = Provider(
        (ref) => GameConfigInput(ref, _NoopRoutes()),
      );
      final input = container.read(inputProvider);
      final game = _game(
        'prey',
        const ApplicationLaunchSpec(executable: 'prey'),
      );
      container.read(gameConfigNavProvider.notifier)
        ..openForGame(game)
        ..focusItem(
          (i) => i is GameConfigPerfItem && i.field == PerfField.sharpness,
        );
      input.handle(NavKey.right);
      await pumpEventQueue();

      // Only sharpness was written; fpsLimit was not restored and re-applied.
      expect(log, ['sharp:4']);
    });

    test('Per-game enhancement rolls back on refresh error', () async {
      final port = _FakeEnhancementPort(mako);
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(() => _Config(const Settings())),
          enhancementPortsProvider.overrideWithValue([port]),
          perfProfileStoreProvider.overrideWithValue(
            _MemoryPerfStore(
              const PerfProfiles(
                global: GamePerfProfile(enhancements: {'mako': 'on'}),
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(configProvider.future);
      await container.read(perfProfilesProvider.future);
      final game = _game(
        'prey',
        const ApplicationLaunchSpec(executable: 'prey'),
      );
      await container.read(enhancementSessionProvider).prepare(game);
      port.failUpdate = true;

      final inputProvider = Provider(
        (ref) => GameConfigInput(ref, _NoopRoutes()),
      );
      final input = container.read(inputProvider);
      container.read(gameConfigNavProvider.notifier)
        ..openForGame(game)
        ..focusItem(
          (i) => i is GameConfigEnhancementItem && i.option == makoOutput,
        );
      input.handle(NavKey.right);
      await pumpEventQueue();

      final profiles = await container.read(perfProfilesProvider.future);
      expect(profiles.apps['local:prey'], isNull);
      expect(container.read(toastProvider)?.severity, ToastSeverity.error);
    });
  });

  group('EppNotifier & AudioRoutesNotifier wave 2A', () {
    test('EppNotifier.step refreshes real system state on error', () async {
      final fake = _FakeEpp(current: 'balance_power', afterError: 'power')
        ..failWrite = true;
      final container = ProviderContainer(
        overrides: [eppPortProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);

      await container.read(eppStateProvider.notifier).refresh();
      await expectLater(
        container.read(eppStateProvider.notifier).step(1),
        throwsA(isA<EppException>()),
      );
      expect(container.read(eppStateProvider).current, 'power');
    });

    test(
      'AudioRoutesNotifier.step refreshes real system state on error',
      () async {
        final fake = _FakeAudioRoute(const [
          AudioRoute(id: '1', name: 'Speakers', isDefault: true),
          AudioRoute(id: '2', name: 'Headset', isDefault: false),
          AudioRoute(id: '3', name: 'HDMI', isDefault: false),
        ], afterErrorId: '3')..failWrite = true;
        final container = ProviderContainer(
          overrides: [audioRoutePortProvider.overrideWithValue(fake)],
        );
        addTearDown(container.dispose);

        await container.read(audioRoutesProvider.notifier).refresh();
        await expectLater(
          container.read(audioRoutesProvider.notifier).step(1),
          throwsA(isA<AudioRouteException>()),
        );
        expect(
          container.read(audioRoutesProvider).firstWhere((r) => r.isDefault).id,
          '3',
        );
      },
    );
  });

  group('Rumble & LED wave 2A', () {
    test('CompositeRumble.isAvailable returns true with external devices', () {
      final composite = CompositeRumble(
        primary: _FakeRumble(available: false),
        external: LinuxEvdevRumble(hasDevices: (_) => true),
      );
      expect(composite.isAvailable(), isTrue);

      final none = CompositeRumble(
        primary: _FakeRumble(available: false),
        external: LinuxEvdevRumble(hasDevices: (_) => false),
      );
      expect(none.isAvailable(), isFalse);
    });

    test(
      'rumbleSyncProvider shows toast on error and re-applies on hotplug',
      () async {
        final rumble = _FakeRumble();
        final input = _HotplugInput();
        final container = ProviderContainer(
          overrides: [
            configProvider.overrideWith(
              () =>
                  _Config(const Settings(rumbleIntensity: RumbleIntensity.low)),
            ),
            rumblePortProvider.overrideWithValue(rumble),
            inputServiceProvider.overrideWithValue(input),
          ],
        );
        addTearDown(container.dispose);
        await container.read(configProvider.future);
        final sub = container.listen(rumbleSyncProvider, (_, _) {});
        addTearDown(sub.close);
        await pumpEventQueue();
        expect(rumble.calls, [RumbleIntensity.low]);

        // Hotplug new external gamepad re-applies intensity.
        rumble.calls.clear();
        input.emit(const [
          InputDeviceInfo(
            eventPath: '/dev/input/event9',
            name: '8BitDo',
            isGamepad: true,
          ),
        ]);
        await pumpEventQueue();
        expect(rumble.calls, [RumbleIntensity.low]);

        // Error surfaces as toast.
        rumble.failWrite = true;
        await container
            .read(configProvider.notifier)
            .saveSettings(const Settings());
        await pumpEventQueue();
        expect(container.read(toastProvider)?.severity, ToastSeverity.error);
      },
    );

    test(
      'QuickMenuInput refreshes open menu after background perf mutation',
      () async {
        final log = <String>[];
        final quick = _FakeQuick(log)..profile = 'balanced';
        final display = _FakeDisplay(log)..fpsLimit = 0;
        final epp = _FakeEpp(current: 'balance_performance');
        final container = ProviderContainer(
          overrides: [
            configProvider.overrideWith(() => _Config(const Settings())),
            displayPerfPortProvider.overrideWithValue(display),
            quickSettingsPortProvider.overrideWithValue(quick),
            perfOverlayPortProvider.overrideWithValue(const _FakeOverlay()),
            eppPortProvider.overrideWithValue(epp),
            perfProfileStoreProvider.overrideWithValue(
              _MemoryPerfStore(
                const PerfProfiles(
                  apps: {
                    'g1': GamePerfProfile(
                      fpsLimit: 30,
                      performanceProfile: 'low-power',
                      epp: 'power',
                    ),
                  },
                ),
              ),
            ),
            quickDelayProvider.overrideWithValue((_) async {}),
          ],
        );
        addTearDown(container.dispose);
        await container.read(configProvider.future);
        await container.read(perfProfilesProvider.future);
        final quickMenuInputProvider = Provider(QuickMenuInput.new);
        container.read(quickMenuInputProvider);

        // Menu closed: background mutation does not refresh closed UI state.
        await container.read(perfProfileApplierProvider).apply('g1');
        await pumpEventQueue();
        expect(container.read(perfMenuProvider).display.fpsLimit, isNull);

        // Open menu and mutate again: UI re-reads fresh hardware state.
        container.read(modalProvider.notifier).show(const QuickMenuState());
        await container.read(perfProfileApplierProvider).restore();
        await pumpEventQueue();
        expect(container.read(perfMenuProvider).display.fpsLimit, 0);
        expect(container.read(quickSettingsProvider).profile, 'balanced');
        expect(container.read(eppStateProvider).current, 'balance_performance');
      },
    );

    test('ledSyncProvider shows toast on error', () async {
      final led = _FakeLed(failWrite: true);
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(() => _Config(const Settings())),
          ledPortProvider.overrideWithValue(led),
        ],
      );
      addTearDown(container.dispose);
      await container.read(configProvider.future);
      container.read(ledSyncProvider);
      await pumpEventQueue();

      expect(container.read(toastProvider)?.severity, ToastSeverity.error);
    });
  });

  group('BluetoothActions wave 2A', () {
    test('powerOn routes through connectivityProvider notifier', () async {
      final radios = _FakeConnectivity();
      final bt = _FakeBluetooth();
      final container = ProviderContainer(
        overrides: [
          connectivityPortProvider.overrideWithValue(radios),
          bluetoothPortProvider.overrideWithValue(bt),
        ],
      );
      addTearDown(container.dispose);

      await container.read(bluetoothActionsProvider).powerOn();
      expect(radios.setBluetoothCalls, 1);
      expect(bt.setPoweredCalls, 0);
      expect(container.read(connectivityProvider).bluetooth, isTrue);
    });
  });

  group('applyLaunchConfig wave 2A', () {
    test(
      'selects CPU affinity strategy from original launchSpec before wrapper',
      () async {
        final topology = buildTopologyFromSiblings(['0,8', '1,9', '2,10']);
        final wineGame = _game(
          'wine:game',
          const ApplicationLaunchSpec(executable: '/usr/bin/umu-run'),
        );
        final prepared = await applyLaunchConfig(
          wineGame,
          prepareEnhancements: (app) async => app.withLaunchSpec(
            app.launchSpec.copyWith(executable: 'mako-launch'),
          ),
          config: const GamePerfProfile(cpuAffinityCores: 2, smtEnabled: true),
          readCpuTopology: () async => topology,
          exeRunner: '',
          commandExists: (_) => true,
        );

        expect(prepared, isA<CatalogApplicationWithLaunchSpec>());
        expect(prepared.launchSpec.executable, 'mako-launch');
        expect(
          prepared.launchSpec.environment['WINE_CPU_TOPOLOGY'],
          '4:0,8,1,9',
        );
      },
    );

    test('Steam game wrapped by mako-launch keeps Noop strategy', () async {
      final topology = buildTopologyFromSiblings(['0,8', '1,9']);
      final steamGame = _game(
        'steam:42',
        const ApplicationLaunchSpec(executable: 'steam', steamAppId: 42),
      );
      final prepared = await applyLaunchConfig(
        steamGame,
        prepareEnhancements: (app) async => app.withLaunchSpec(
          app.launchSpec.copyWith(executable: 'mako-launch'),
        ),
        config: const GamePerfProfile(cpuAffinityCores: 1),
        readCpuTopology: () async => topology,
        exeRunner: '',
        commandExists: (_) => true,
      );

      expect(prepared.launchSpec.executable, 'mako-launch');
      expect(prepared.launchSpec.environment, isEmpty);
    });
  });
}
