import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/app/power_source_profile_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/battery/application/battery_port.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/battery/models/power_source_profile_state.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/epp_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_applier.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';

final _settingsState = StateProvider<Settings>((_) => const Settings());

class _Battery implements BatteryPort {
  _Battery() {
    addTearDown(closeSinks);
  }

  Future<void> closeSinks() => events.close();

  final events = StreamController<BatteryStatus?>.broadcast(sync: true);

  @override
  Stream<BatteryStatus?> watch() => events.stream;

  @override
  Future<void> dispose() async {}
}

class _RecordingApplier extends PerfProfileApplier {
  _RecordingApplier()
    : super(
        profiles: () async => PerfProfiles.empty,
        display: const UnsupportedDisplayPerf(),
        quick: const UnsupportedQuickSettings(),
        overlay: const UnsupportedPerfOverlay(),
      );

  final calls = <String>[];
  final _psListeners = <void Function()>{};

  @override
  void Function() addPowerSourceManualOverrideListener(
    void Function() listener,
  ) {
    _psListeners.add(listener);
    return () => _psListeners.remove(listener);
  }

  void triggerPowerSourceManualOverride() {
    for (final listener in List.of(_psListeners)) {
      listener();
    }
  }

  @override
  Future<List<PerfField>> applyPowerSourceProfile({
    required bool pluggedIn,
    required int tdpWatts,
    required int refreshRate,
  }) async {
    calls.add('apply:$tdpWatts:$refreshRate');
    return const [];
  }

  @override
  Future<List<PerfField>> clearPowerSourceProfile() async {
    calls.add('clear');
    return const [];
  }
}

class _FakeDisplay implements DisplayPerfPort {
  _FakeDisplay(this.log, {this.refreshRate = 120});

  final List<String> log;
  int? refreshRate;
  int? fpsLimit = 0;
  final List<int> screenRates = const [60, 120, 144];
  int? sharpness;

  /// When set, `read` waits for it.
  Completer<void>? gate;

  @override
  Future<DisplayPerfState> read() async {
    await gate?.future;
    return DisplayPerfState(
      refreshRate: refreshRate,
      fpsLimit: fpsLimit,
      sharpness: sharpness,
      screenRates: screenRates,
    );
  }

  @override
  Future<int?> readActiveRate() async => refreshRate;

  @override
  Future<void> setRefreshRate(int hz) async {
    refreshRate = hz;
    log.add('hz:$hz');
  }

  @override
  Future<void> setFpsLimit(int fps) async {
    fpsLimit = fps;
    log.add('fps:$fps');
  }

  @override
  Future<void> setScalingFilter(ScalingFilter f) async {}
  @override
  Future<void> setScalingMode(ScalingMode m) async {}
  @override
  Future<void> setSharpness(int l) async {
    sharpness = l;
    log.add('sharp:$l');
  }

  @override
  Future<void> setAllowTearing({required bool allow}) async {}
  @override
  Future<void> setVrs(VrsMode m) async {}
  @override
  Future<void> dispose() async {}
}

class _FakeQuick implements QuickSettingsPort {
  _FakeQuick(this.log, {this.profile = 'balanced', this.tdpWatts = 20});

  final List<String> log;
  String profile;
  int tdpWatts;
  List<String> profiles = const ['low-power', 'balanced', 'custom'];

  @override
  Future<double?> readBrightness() async => null;

  @override
  Future<QuickSettings> read() async => QuickSettings(
    profiles: profiles,
    profile: profile,
    tdp: profile == customProfile
        ? TdpRange(min: 4, max: 30, current: tdpWatts)
        : null,
  );

  @override
  Future<TdpRange?> readTdp() async => profile == customProfile
      ? TdpRange(min: 4, max: 30, current: tdpWatts)
      : null;

  @override
  Future<void> setPerformanceProfile(String id) async {
    profile = id;
    log.add('prof:$id');
  }

  @override
  Future<void> setTdp(int w) async {
    tdpWatts = w;
    log.add('tdp:$w');
  }

  @override
  Future<void> setBrightness(double v) async {}
  @override
  Future<void> setVolume(double v) async {}
  @override
  Future<void> setVolumeMuted({required bool muted}) async {}
  @override
  Future<void> setGpuClock(int? mhz) async {}
  @override
  Future<void> setCpuBoost({required bool enabled}) async {}
  @override
  Future<void> setSmt({required bool enabled}) async {}
  @override
  Future<void> setCpuCores(int count) async {}
  @override
  Future<void> dispose() async {}
}

class _FakeEpp implements EppPort {
  _FakeEpp({
    this.options = const ['power', 'balance_power', 'balance_performance'],
    this.current = 'balance_performance',
    this.failWrite = false,
  });

  final bool available = true;
  final List<String> options;
  String? current;
  final bool failRead = false;
  bool failWrite;
  final log = <String>[];

  @override
  bool isAvailable() => available;

  @override
  Future<List<String>> availablePreferences() async {
    if (failRead) throw const EppException('read failed');
    return options;
  }

  @override
  Future<String?> read() async {
    if (failRead) throw const EppException('read failed');
    return current;
  }

  @override
  Future<void> setPreference(String pref) async {
    if (failWrite) throw const EppException('write failed');
    current = pref;
    log.add('epp:$pref');
  }

  @override
  Future<void> dispose() async {}
}

BatteryStatus _ac([int percent = 80]) =>
    BatteryStatus(percent: percent, charge: BatteryCharge.charging);

BatteryStatus _battery([int percent = 70]) => BatteryStatus(percent: percent);

void main() {
  group('PowerSourceProfileState', () {
    test('value equality and hashCode', () {
      expect(
        const PowerSourceProfileInactive(),
        const PowerSourceProfileInactive(),
      );
      expect(
        const PowerSourceProfileInactive().hashCode,
        const PowerSourceProfileInactive().hashCode,
      );
      expect(
        const PowerSourceProfileActive(
          pluggedIn: true,
          tdpWatts: 25,
          refreshRate: 144,
        ),
        const PowerSourceProfileActive(
          pluggedIn: true,
          tdpWatts: 25,
          refreshRate: 144,
        ),
      );
      expect(
        const PowerSourceProfileActive(
          pluggedIn: true,
          tdpWatts: 25,
          refreshRate: 144,
        ),
        isNot(
          const PowerSourceProfileActive(
            pluggedIn: false,
            tdpWatts: 25,
            refreshRate: 144,
          ),
        ),
      );
      expect(
        const PowerSourceProfileOverriddenUntilChange(pluggedIn: false),
        const PowerSourceProfileOverriddenUntilChange(pluggedIn: false),
      );
      expect(
        const PowerSourceProfileOverriddenUntilChange(pluggedIn: false),
        isNot(const PowerSourceProfileOverriddenUntilChange(pluggedIn: true)),
      );
    });
  });

  group('PowerSourceProfileNotifier', () {
    (ProviderContainer, _Battery, _RecordingApplier) setUpController({
      Settings settings = const Settings(),
    }) {
      final battery = _Battery();
      final applier = _RecordingApplier();
      final container = ProviderContainer(
        overrides: [
          batteryPortProvider.overrideWithValue(battery),
          perfProfileApplierProvider.overrideWithValue(applier),
          settingsProvider.overrideWith((ref) => ref.watch(_settingsState)),
        ],
      );
      addTearDown(container.dispose);
      container.read(_settingsState.notifier).state = settings;
      container.listen(powerSourceProfileStateProvider, (_, _) {});
      return (container, battery, applier);
    }

    test('switches between AC and battery targets on plug/unplug', () {
      final (container, battery, applier) = setUpController();
      expect(
        container.read(powerSourceProfileStateProvider),
        const PowerSourceProfileInactive(),
      );

      battery.events.add(_ac());
      expect(
        container.read(powerSourceProfileStateProvider),
        const PowerSourceProfileActive(
          pluggedIn: true,
          tdpWatts: 25,
          refreshRate: 144,
        ),
      );
      expect(applier.calls, ['apply:25:144']);

      // Same state does not re-apply.
      battery.events.add(_ac(85));
      expect(applier.calls, ['apply:25:144']);

      // Unplug switches to battery target.
      battery.events.add(_battery());
      expect(
        container.read(powerSourceProfileStateProvider),
        const PowerSourceProfileActive(
          pluggedIn: false,
          tdpWatts: 15,
          refreshRate: 60,
        ),
      );
      expect(applier.calls, ['apply:25:144', 'apply:15:60']);
    });

    test('manual override persists until next plug/unplug transition', () {
      final (container, battery, applier) = setUpController();

      battery.events.add(_battery(60));
      expect(
        container.read(powerSourceProfileStateProvider),
        isA<PowerSourceProfileActive>(),
      );

      applier.triggerPowerSourceManualOverride();
      expect(
        container.read(powerSourceProfileStateProvider),
        const PowerSourceProfileOverriddenUntilChange(pluggedIn: false),
      );

      // Still on battery: stay overridden.
      applier.calls.clear();
      battery.events.add(_battery(50));
      expect(
        container.read(powerSourceProfileStateProvider),
        const PowerSourceProfileOverriddenUntilChange(pluggedIn: false),
      );
      expect(applier.calls, isEmpty);

      // Plugging in clears override and applies AC target.
      battery.events.add(_ac(50));
      expect(
        container.read(powerSourceProfileStateProvider),
        const PowerSourceProfileActive(
          pluggedIn: true,
          tdpWatts: 25,
          refreshRate: 144,
        ),
      );
      expect(applier.calls, ['apply:25:144']);
    });

    test('does nothing when disabled and clears when disabled later', () {
      final (container, battery, applier) = setUpController(
        settings: const Settings(
          powerProfile: PowerProfileSettings(enabled: false),
        ),
      );
      battery.events.add(_ac());
      expect(
        container.read(powerSourceProfileStateProvider),
        const PowerSourceProfileInactive(),
      );
      expect(applier.calls, isEmpty);

      container.read(_settingsState.notifier).state = const Settings(
        powerProfile: PowerProfileSettings(acTdpWatts: 28),
      );
      expect(
        container.read(powerSourceProfileStateProvider),
        const PowerSourceProfileActive(
          pluggedIn: true,
          tdpWatts: 28,
          refreshRate: 144,
        ),
      );
      expect(applier.calls, ['apply:28:144']);

      container.read(_settingsState.notifier).state = const Settings(
        powerProfile: PowerProfileSettings(enabled: false),
      );
      expect(
        container.read(powerSourceProfileStateProvider),
        const PowerSourceProfileInactive(),
      );
      expect(applier.calls, ['apply:28:144', 'clear']);
    });
  });

  group('PerfProfileApplier Eco + EPP & AC/Battery priority', () {
    test('Eco Max sets EPP to power and restores previous on clear', () async {
      final log = <String>[];
      final display = _FakeDisplay(log, refreshRate: 144);
      final quick = _FakeQuick(log, profile: customProfile);
      final epp = _FakeEpp();
      final applier = PerfProfileApplier(
        profiles: () async => PerfProfiles.empty,
        display: display,
        quick: quick,
        overlay: const UnsupportedPerfOverlay(),
        epp: epp,
        delay: (_) async {},
      );

      await applier.begin('game');
      await applier.applyEcoCap(tdpWatts: 10, fpsLimit: 30);

      expect(epp.current, 'power');
      expect(epp.log, ['epp:power']);

      await applier.clearEcoCap();
      expect(epp.current, 'balance_performance');
      expect(epp.log, ['epp:power', 'epp:balance_performance']);
    });

    test('Eco Max restores EPP on game exit restore()', () async {
      final log = <String>[];
      final display = _FakeDisplay(log, refreshRate: 144);
      final quick = _FakeQuick(log, profile: customProfile);
      final epp = _FakeEpp(current: 'performance');
      final applier = PerfProfileApplier(
        profiles: () async => PerfProfiles.empty,
        display: display,
        quick: quick,
        overlay: const UnsupportedPerfOverlay(),
        epp: epp,
        delay: (_) async {},
      );

      await applier.begin('game');
      await applier.applyEcoCap(tdpWatts: 10, fpsLimit: 30);
      expect(epp.current, 'power');

      await applier.restore();
      expect(epp.current, 'performance');
    });

    test(
      'Eco Max ignores EPP failure and leaves Eco working cleanly',
      () async {
        final log = <String>[];
        final display = _FakeDisplay(log, refreshRate: 144);
        final quick = _FakeQuick(log, profile: customProfile);
        final epp = _FakeEpp(failWrite: true);
        final applier = PerfProfileApplier(
          profiles: () async => PerfProfiles.empty,
          display: display,
          quick: quick,
          overlay: const UnsupportedPerfOverlay(),
          epp: epp,
          delay: (_) async {},
        );

        await applier.begin('game');
        final failed = await applier.applyEcoCap(tdpWatts: 10, fpsLimit: 30);
        expect(failed, isEmpty);
        expect(display.refreshRate, 60);
        expect(display.fpsLimit, 30);
        expect(quick.tdpWatts, 10);
        expect(epp.current, 'balance_performance');
      },
    );

    test(
      'Eco Max skips EPP when unavailable or power pref not supported',
      () async {
        final log = <String>[];
        final display = _FakeDisplay(log, refreshRate: 144);
        final quick = _FakeQuick(log, profile: customProfile);
        final epp = _FakeEpp(
          options: const ['balance_performance', 'performance'],
        );
        final applier = PerfProfileApplier(
          profiles: () async => PerfProfiles.empty,
          display: display,
          quick: quick,
          overlay: const UnsupportedPerfOverlay(),
          epp: epp,
          delay: (_) async {},
        );

        await applier.begin('game');
        await applier.applyEcoCap(tdpWatts: 10, fpsLimit: 30);
        expect(epp.log, isEmpty);
        expect(epp.current, 'balance_performance');
      },
    );

    test(
      'Eco Max takes priority over battery profile and restores it on clear',
      () async {
        final log = <String>[];
        final display = _FakeDisplay(log, refreshRate: 144);
        final quick = _FakeQuick(log, profile: customProfile, tdpWatts: 25);
        final applier = PerfProfileApplier(
          profiles: () async => PerfProfiles.empty,
          display: display,
          quick: quick,
          overlay: const UnsupportedPerfOverlay(),
          delay: (_) async {},
        );

        await applier.begin('game');
        await applier.applyPowerSourceProfile(
          pluggedIn: false,
          tdpWatts: 15,
          refreshRate: 60,
        );
        expect(quick.tdpWatts, 15);
        expect(display.refreshRate, 60);

        await applier.applyEcoCap(tdpWatts: 10, fpsLimit: 30);
        expect(quick.tdpWatts, 10);
        expect(display.fpsLimit, 30);

        // Changing power source target while Eco is active must not overwrite Eco.
        await applier.applyPowerSourceProfile(
          pluggedIn: true,
          tdpWatts: 25,
          refreshRate: 144,
        );
        expect(quick.tdpWatts, 10);
        expect(display.refreshRate, 60);

        // Clearing Eco lands on the power-source target current by then.
        await applier.clearEcoCap();
        expect(quick.tdpWatts, 25);
        expect(display.refreshRate, 144);
      },
    );

    test(
      'markTouched invokes onPowerSourceManualOverride for managed fields',
      () async {
        for (final field in const [
          PerfField.tdpWatts,
          PerfField.performanceProfile,
          PerfField.refreshRate,
          PerfField.fpsLimit,
        ]) {
          final log = <String>[];
          final applier = PerfProfileApplier(
            profiles: () async => PerfProfiles.empty,
            display: _FakeDisplay(log),
            quick: _FakeQuick(log),
            overlay: const UnsupportedPerfOverlay(),
            delay: (_) async {},
          );
          var called = 0;
          applier.addPowerSourceManualOverrideListener(() => called++);

          await applier.begin('game');
          await applier.applyPowerSourceProfile(
            pluggedIn: false,
            tdpWatts: 15,
            refreshRate: 60,
          );
          applier.markTouched(field);

          expect(called, 1, reason: 'expected override for ${field.name}');
          // La couche est retirée : un second réglage ne l'annule plus.
          applier.markTouched(field);
          expect(called, 1);
        }
      },
    );

    test(
      'priority: manual override > Eco Max (power) > saved game/global EPP',
      () async {
        final log = <String>[];
        final display = _FakeDisplay(log, refreshRate: 144);
        final quick = _FakeQuick(log, profile: customProfile, tdpWatts: 25);
        final epp = _FakeEpp(current: 'default');
        var ecoOverridden = 0;
        var psOverridden = 0;
        final applier = PerfProfileApplier(
          profiles: () async => const PerfProfiles(
            global: GamePerfProfile(epp: 'balance_performance'),
            apps: {'g': GamePerfProfile(epp: 'performance')},
          ),
          display: display,
          quick: quick,
          overlay: const UnsupportedPerfOverlay(),
          epp: epp,
          delay: (_) async {},
        );
        applier.addEcoManualOverrideListener(() => ecoOverridden++);
        applier.addPowerSourceManualOverrideListener(() => psOverridden++);

        // 1. Game profile applies saved EPP ('performance').
        await applier.apply('g');
        expect(epp.current, 'performance');

        // 2. Eco Max overrides saved game EPP with 'power'.
        await applier.applyEcoCap(tdpWatts: 10, fpsLimit: 30);
        expect(epp.current, 'power');

        // 3. Clearing Eco Max restores saved game EPP ('performance').
        await applier.clearEcoCap();
        expect(epp.current, 'performance');

        // 4. Manual EPP tweak overrides Eco Max without reverting or firing
        // power-source override.
        await applier.applyPowerSourceProfile(
          pluggedIn: false,
          tdpWatts: 15,
          refreshRate: 60,
        );
        await applier.applyEcoCap(tdpWatts: 10, fpsLimit: 30);
        expect(epp.current, 'power');
        epp.current = 'balance_power';
        applier.markTouched(PerfField.epp);
        expect(ecoOverridden, 1);
        expect(psOverridden, 0);
        expect(applier.isEcoCapActive, isFalse);

        epp.log.clear();
        await applier.clearEcoCap();
        expect(epp.log, isEmpty);
        expect(epp.current, 'balance_power');

        // 5. Exiting the game restores global EPP ('balance_performance').
        await applier.restore();
        expect(epp.current, 'balance_performance');
      },
    );
  });

  group('PerfProfileApplier transient layers', () {
    late List<String> log;
    late _FakeDisplay display;
    late _FakeQuick quick;
    late PerfProfileApplier applier;

    setUp(() {
      log = [];
      display = _FakeDisplay(log, refreshRate: 144);
      quick = _FakeQuick(log, profile: customProfile, tdpWatts: 25);
      applier = PerfProfileApplier(
        profiles: () async => PerfProfiles.empty,
        display: display,
        quick: quick,
        overlay: const UnsupportedPerfOverlay(),
        delay: (_) async {},
      );
    });

    test('Eco reaches a running game that had nothing to apply', () async {
      await applier.apply('g');
      await applier.applyEcoCap(tdpWatts: 8, fpsLimit: 40);

      expect(applier.isEcoCapActive, isTrue);
      expect(quick.tdpWatts, 8);
      expect(display.fpsLimit, 40);
      expect(display.refreshRate, 60);

      await applier.restore();
      expect(quick.tdpWatts, 25);
      expect(display.fpsLimit, 0);
      expect(display.refreshRate, 144);
    });

    test('clearing Eco lands on the current power-source target', () async {
      await applier.applyPowerSourceProfile(
        pluggedIn: false,
        tdpWatts: 12,
        refreshRate: 60,
      );
      await applier.apply('g');
      await applier.applyEcoCap(tdpWatts: 8, fpsLimit: 40);
      await applier.applyPowerSourceProfile(
        pluggedIn: true,
        tdpWatts: 28,
        refreshRate: 144,
      );
      expect(quick.tdpWatts, 8);
      expect(display.refreshRate, 60);

      await applier.clearEcoCap();
      expect(quick.tdpWatts, 28);
      expect(display.refreshRate, 144);
      expect(display.fpsLimit, 0);
    });

    test('a manual change made during a pending job is not lost', () async {
      display.sharpness = 5;
      await applier.begin('g');
      final gate = display.gate = Completer<void>();
      final eco = applier.applyEcoCap(tdpWatts: 8, fpsLimit: 40);
      await pumpEventQueue();
      await display.setSharpness(15);
      applier.markTouched(PerfField.sharpness);
      gate.complete();
      await eco;

      await applier.restore();
      expect(display.sharpness, 5);
    });

    test(
      'a cancelled Eco cap is not undone by a later source change',
      () async {
        await applier.apply('g');
        await applier.applyPowerSourceProfile(
          pluggedIn: false,
          tdpWatts: 12,
          refreshRate: 60,
        );
        await applier.applyEcoCap(tdpWatts: 8, fpsLimit: 40);
        applier.markTouched(PerfField.fpsLimit);
        log.clear();

        await applier.applyPowerSourceProfile(
          pluggedIn: true,
          tdpWatts: 28,
          refreshRate: 144,
        );
        expect(log, ['hz:144', 'tdp:28']);
        expect(display.fpsLimit, 40);

        await applier.restore();
        expect(display.fpsLimit, 0);
      },
    );

    group('on battery', () {
      Future<void> play(
        GamePerfProfile profile, {
        required bool pluggedIn,
      }) async {
        applier = PerfProfileApplier(
          profiles: () async => PerfProfiles(apps: {'g': profile}),
          display: display,
          quick: quick,
          overlay: const UnsupportedPerfOverlay(),
          delay: (_) async {},
        );
        await applier.applyPowerSourceProfile(
          pluggedIn: pluggedIn,
          tdpWatts: pluggedIn ? 25 : 15,
          refreshRate: pluggedIn ? 144 : 60,
        );
        await applier.apply('g');
      }

      const low = GamePerfProfile(
        performanceProfile: customProfile,
        tdpWatts: 8,
      );

      test('a game saved lower keeps its TDP', () async {
        await play(low, pluggedIn: false);
        expect(quick.tdpWatts, 8);
        expect(display.refreshRate, 60);
      });

      test('a game saved higher is capped, then restored', () async {
        await play(
          const GamePerfProfile(
            performanceProfile: customProfile,
            tdpWatts: 20,
          ),
          pluggedIn: false,
        );
        expect(quick.tdpWatts, 15);
        await applier.restore();
        expect(quick.tdpWatts, 25);
      });

      test('plugging in raises, unplugging gives the game TDP back', () async {
        await play(low, pluggedIn: false);
        await applier.applyPowerSourceProfile(
          pluggedIn: true,
          tdpWatts: 25,
          refreshRate: 144,
        );
        expect(quick.tdpWatts, 25);
        await applier.applyPowerSourceProfile(
          pluggedIn: false,
          tdpWatts: 15,
          refreshRate: 60,
        );
        expect(quick.tdpWatts, 8);
      });

      test('the low-power mode is not left', () async {
        await play(
          const GamePerfProfile(performanceProfile: 'low-power'),
          pluggedIn: false,
        );
        expect(quick.profile, 'low-power');
      });
    });
  });
}
