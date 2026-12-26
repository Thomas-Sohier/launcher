import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/epp_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_applier.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

class _Display implements DisplayPerfPort {
  _Display(
    this.log, {
    this.refreshRate = 60,
    this.screenRates = const [],
    this.activeRate,
  });
  final List<String> log;
  bool failFps = false;
  int? fpsLimit = 0;
  int? refreshRate;
  List<int> screenRates;
  int? activeRate;
  @override
  Future<int?> readActiveRate() async => activeRate;
  @override
  Future<DisplayPerfState> read() async => DisplayPerfState(
    fpsLimit: fpsLimit,
    refreshRate: refreshRate,
    sharpness: 5,
    allowTearing: false,
    screenRates: screenRates,
  );
  @override
  Future<void> setFpsLimit(int fps) async {
    if (failFps) {
      throw const DisplayPerfException(DisplayPerfSetting.fpsLimit, 'x');
    }
    log.add('fps:$fps');
  }

  @override
  Future<void> setRefreshRate(int hz) async => log.add('hz:$hz');
  @override
  Future<void> setScalingFilter(ScalingFilter f) async => log.add('filter:$f');
  @override
  Future<void> setScalingMode(ScalingMode m) async => log.add('mode:$m');
  @override
  Future<void> setSharpness(int l) async => log.add('sharp:$l');
  @override
  Future<void> setAllowTearing({required bool allow}) async =>
      log.add('tear:$allow');
  @override
  Future<void> setVrs(VrsMode m) async => log.add('vrs:$m');

  @override
  Future<void> dispose() async {}
}

class _Quick implements QuickSettingsPort {
  _Quick(this.log);
  final List<String> log;
  @override
  Future<double?> readBrightness() async => null;
  @override
  Future<QuickSettings> read() async => QuickSettings(
    profiles: availableProfiles,
    profile: profile,
    tdp: await _peek(),
    gpuClock: gpuClock,
    cpuBoost: cpuBoost,
    smtEnabled: smtEnabled,
    cpuCores: cpuCores,
  );
  List<String> availableProfiles = const ['balanced', 'custom'];
  GpuClockRange? gpuClock = const GpuClockRange(
    min: 800,
    max: 2700,
    current: 800,
    manual: false,
  );
  bool? cpuBoost;
  bool? smtEnabled;
  CpuCoresRange? cpuCores;
  String profile = 'balanced';
  TdpRange tdpRange = const TdpRange(min: 4, max: 30, current: 15);

  /// Relectures pendant lesquelles l'interface TDP n'est pas encore là.
  int late = 0;

  Future<TdpRange?> _peek() async =>
      profile == 'custom' && late == 0 ? tdpRange : null;

  @override
  Future<TdpRange?> readTdp() async {
    if (late > 0) {
      late--;
      return null;
    }
    return _peek();
  }

  @override
  Future<void> setBrightness(double v) async {}
  @override
  Future<void> setVolume(double v) async {}
  @override
  Future<void> setVolumeMuted({required bool muted}) async {}
  @override
  Future<void> setPerformanceProfile(String id) async {
    profile = id;
    log.add('prof:$id');
  }

  @override
  Future<void> setTdp(int w) async => log.add('tdp:$w');
  @override
  Future<void> setGpuClock(int? mhz) async => log.add('gpu:$mhz');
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

class _Overlay implements PerfOverlayPort {
  _Overlay(this.log);
  final List<String> log;
  @override
  bool get isAvailable => true;
  @override
  Future<PerfOverlayLevel?> read() async => PerfOverlayLevel.off;
  @override
  Future<void> set(PerfOverlayLevel l) async => log.add('hud:${l.name}');
}

class _Epp implements EppPort {
  _Epp(this.log, {this.current = 'balance_performance'});

  final List<String> log;
  String? current;
  bool failWrite = false;
  List<String> options = const [
    'default',
    'power',
    'balance_power',
    'balance_performance',
    'performance',
  ];

  @override
  bool isAvailable() => true;

  @override
  Future<List<String>> availablePreferences() async => options;

  @override
  Future<String?> read() async => current;

  @override
  Future<void> setPreference(String pref) async {
    if (failWrite) throw const EppException('write failed');
    current = pref;
    log.add('epp:$pref');
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  group('PerfProfiles', () {
    test('effective = global + override, nulls inherit', () {
      const p = PerfProfiles(
        global: GamePerfProfile(
          fpsLimit: 60,
          tdpWatts: 15,
          epp: 'balance_performance',
        ),
        apps: {'steam:1': GamePerfProfile(fpsLimit: 30)},
      );
      final e = p.effectiveFor('steam:1');
      expect(e.fpsLimit, 30);
      expect(e.tdpWatts, 15);
      expect(e.epp, 'balance_performance');
      expect(p.effectiveFor('other').fpsLimit, 60);
      expect(p.effectiveFor('other').epp, 'balance_performance');

      const override = GamePerfProfile(epp: 'performance');
      expect(override.over(p.global).epp, 'performance');
      expect(override.withField(PerfField.epp, null).epp, isNull);
    });

    test('disabled override and disabled global are ignored', () {
      final p = PerfProfiles(
        global: const GamePerfProfile(fpsLimit: 60),
        apps: {
          'a': const GamePerfProfile(fpsLimit: 30).withEnabled(enabled: false),
        },
      );
      expect(p.effectiveFor('a').fpsLimit, 60);
      final off = p.withGlobal(p.global.withEnabled(enabled: false));
      expect(off.effectiveFor('a').isEmpty, isTrue);
    });
  });

  group('PerfProfiles', () {
    const game = GamePerfProfile(fpsLimit: 30);
    const other = GamePerfProfile(fpsLimit: 60);

    test('equal by content, whatever the order of the games', () {
      final ab = PerfProfiles.empty.withApp('a', game).withApp('b', other);
      final ba = PerfProfiles.empty.withApp('b', other).withApp('a', game);
      expect(ab, ba);
      expect(ab.hashCode, ba.hashCode);
      expect(ab, isNot(ab.withApp('a', other)));
      expect(ab, isNot(ab.withoutApp('a')));
      expect(ab, isNot(ab.withGlobal(game)));
    });

    test('copies cannot be changed in place', () {
      final one = PerfProfiles.empty.withApp('a', game);
      expect(() => one.apps['b'] = other, throwsUnsupportedError);
      expect(
        () => one.withoutApp('a').apps['b'] = other,
        throwsUnsupportedError,
      );
    });
  });

  group('FilePerfProfileStore', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('perf'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('round trip, default path under XDG_STATE_HOME', () async {
      final store = FilePerfProfileStore(
        environment: {'XDG_STATE_HOME': dir.path, 'HOME': '/nope'},
      );
      expect(store.path, '${dir.path}/switch-launcher/perf_profiles.json');
      const profiles = PerfProfiles(
        global: GamePerfProfile(
          fpsLimit: 60,
          scalingFilter: ScalingFilter.fsr,
          epp: 'balance_power',
        ),
        apps: {
          'games:/x': GamePerfProfile(
            vrs: VrsMode.x2,
            perfOverlayLevel: PerfOverlayLevel.fps,
            gpuClockMhz: 1200,
            epp: 'performance',
          ),
        },
      );
      await store.write(profiles);
      final back = await store.read();
      expect(back.global, profiles.global);
      expect(back, profiles);
      expect(back.apps.clear, throwsUnsupportedError);
    });

    test('missing or damaged file gives empty profiles', () async {
      final store = FilePerfProfileStore(path: '${dir.path}/p.json');
      expect((await store.read()).global.isEmpty, isTrue);
      File('${dir.path}/p.json').writeAsStringSync('{nope');
      expect((await store.read()).apps, isEmpty);
    });

    test('a failed write is a StoreException', () async {
      File('${dir.path}/taken').writeAsStringSync('');
      final store = FilePerfProfileStore(path: '${dir.path}/taken/p.json');
      await expectLater(
        store.write(PerfProfiles.empty),
        throwsA(isA<StoreException>()),
      );
    });
  });

  group('PerfProfileApplier', () {
    late List<String> log;
    late _Display display;
    late PerfProfiles profiles;
    late PerfProfileApplier applier;

    setUp(() {
      log = [];
      display = _Display(log);
      profiles = const PerfProfiles(
        global: GamePerfProfile(refreshRate: 90),
        apps: {
          'g': GamePerfProfile(
            fpsLimit: 40,
            tdpWatts: 10,
            performanceProfile: 'custom',
            gpuClockMhz: 1000,
            perfOverlayLevel: PerfOverlayLevel.fps,
          ),
        },
      );
      applier = PerfProfileApplier(
        profiles: () async => profiles,
        display: display,
        quick: _Quick(log),
        overlay: _Overlay(log),
      );
    });

    test('applies effective profile once, profile before TDP', () async {
      await applier.apply('g');
      await applier.apply('g');
      expect(log, [
        'prof:custom',
        'tdp:10',
        'gpu:1000',
        'fps:40',
        'hz:90',
        'hud:fps',
      ]);
      expect(applier.appliedId, 'g');
    });

    test('restore: global where set, baseline elsewhere', () async {
      await applier.apply('g');
      log.clear();
      await applier.restore();
      expect(log, ['prof:balanced', 'gpu:null', 'fps:0', 'hz:90', 'hud:off']);
      expect(applier.appliedId, isNull);
      log.clear();
      await applier.restore();
      expect(log, isEmpty);
    });

    test('begin + markTouched: a hand-set field is restored on exit', () async {
      profiles = PerfProfiles.empty;
      final fresh = PerfProfileApplier(
        profiles: () async => profiles,
        display: display,
        quick: _Quick(log),
        overlay: _Overlay(log),
      );
      await fresh.begin('g');
      await fresh.begin('g'); // idempotent
      expect(fresh.appliedId, 'g');
      expect(log, isEmpty);
      fresh.markTouched(PerfField.fpsLimit);
      await fresh.restore();
      expect(log, ['fps:0']);
      expect(fresh.appliedId, isNull);
    });

    test(
      'only the global applies to an unknown game; nothing if empty',
      () async {
        await applier.apply('unknown_game');
        expect(log, ['hz:90']);
        profiles = PerfProfiles.empty;
        final fresh = PerfProfileApplier(
          profiles: () async => profiles,
          display: display,
          quick: _Quick(log),
          overlay: _Overlay(log),
        );
        log.clear();
        await fresh.apply('x');
        await fresh.restore();
        expect(log, isEmpty);
      },
    );

    test('a failing setting does not stop the others', () async {
      display.failFps = true;
      final failed = await applier.apply('g');
      expect(failed, [PerfField.fpsLimit]);
      expect(log, contains('hud:fps'));
    });

    test('TDP waits for the interface after switching to custom, on the '
        'way in and out', () async {
      final quick = _Quick(log)..late = 3;
      var waits = 0;
      final slow = PerfProfileApplier(
        profiles: () async => profiles,
        display: display,
        quick: quick,
        overlay: _Overlay(log),
        delay: (_) async => waits++,
      );
      await slow.apply('g');
      expect(log.take(2), ['prof:custom', 'tdp:10']);
      expect(waits, 3);

      // Back to a custom baseline: the TDP is restored too.
      await slow.restore();
      quick.profile = 'custom';
      await slow.apply('g');
      log.clear();
      quick.late = 2;
      await slow.restore();
      expect(log.take(2), ['prof:custom', 'tdp:15']);
    });

    test('stored TDP and GPU clock are brought into the range', () async {
      for (final (tdp, mhz, expected) in [
        (500, 9000, ['tdp:30', 'gpu:2700']),
        (0, 1, ['tdp:4', 'gpu:800']),
      ]) {
        log.clear();
        profiles = PerfProfiles(
          global: GamePerfProfile(
            performanceProfile: 'custom',
            tdpWatts: tdp,
            gpuClockMhz: mhz,
          ),
        );
        await PerfProfileApplier(
          profiles: () async => profiles,
          display: display,
          quick: _Quick(log),
          overlay: _Overlay(log),
        ).apply('g');
        expect(log, ['prof:custom', ...expected]);
      }
    });

    test('without a known range, neither is written', () async {
      final failed = await PerfProfileApplier(
        profiles: () async => profiles,
        display: display,
        quick: _Quick(log)
          ..late = 1000
          ..gpuClock = null,
        overlay: _Overlay(log),
        delay: (_) async {},
      ).apply('g');
      expect(failed, [PerfField.tdpWatts, PerfField.gpuClockMhz]);
      expect(log, ['prof:custom', 'fps:40', 'hz:90', 'hud:fps']);
    });

    test('a TDP outside the custom profile is not written', () async {
      profiles = const PerfProfiles(global: GamePerfProfile(tdpWatts: 12));
      await applier.apply('g');
      expect(log, isEmpty);
    });

    test('switching game restores before applying', () async {
      await applier.apply('g');
      log.clear();
      await applier.apply('h');
      expect(log.first, 'prof:balanced');
      expect(applier.appliedId, 'h');
    });

    group('home power-save', () {
      test('caps refresh rate to 60 Hz and TDP to 8 W without modifying '
          'global profiles', () async {
        final d = _Display(log, refreshRate: 144, screenRates: [60, 120, 144]);
        final q = _Quick(log);
        const saved = PerfProfiles(global: GamePerfProfile(refreshRate: 144));
        final home = PerfProfileApplier(
          profiles: () async => saved,
          display: d,
          quick: q,
          overlay: _Overlay(log),
          delay: (_) async {},
        );

        await home.enterHome();
        expect(log, ['hz:60', 'fps:60', 'prof:custom', 'tdp:8']);
        expect(home.isHomePowerSave, isTrue);
        expect(home.appliedId, isNull);
        // Saved global profile untouched.
        expect(saved.global.refreshRate, 144);
        expect(saved.global.tdpWatts, isNull);

        // Idempotent while already on Home.
        log.clear();
        await home.enterHome();
        expect(log, isEmpty);
      });

      test(
        'caps dynamic refresh (0) when active rate is above 60 Hz and restores '
        'explicit max refresh rate on exit',
        () async {
          final d = _Display(
            log,
            refreshRate: 0,
            screenRates: [60, 144],
            activeRate: 144,
          );
          final q = _Quick(log)..availableProfiles = const [];
          final home = PerfProfileApplier(
            profiles: () async => PerfProfiles.empty,
            display: d,
            quick: q,
            overlay: _Overlay(log),
          );
          await home.enterHome();
          expect(log, ['hz:60', 'fps:60']);

          // Exiting home power-save with dynamic baseline (0) and unlimited
          // fpsLimit (0) must explicitly push 144 Hz instead of 0.
          log.clear();
          await home.restore();
          expect(log, ['fps:0', 'hz:144']);

          // When active rate is already <= 60 Hz, nothing written.
          log.clear();
          d.activeRate = 60;
          await home.enterHome();
          expect(log, isEmpty);
          expect(home.isHomePowerSave, isFalse);
        },
      );

      test(
        'skips refresh cap if 60 Hz is unsupported or already <= 60 Hz',
        () async {
          final no60 = _Display(
            log,
            refreshRate: 120,
            screenRates: [48, 90, 120],
          );
          final q = _Quick(log)..availableProfiles = const [];
          await PerfProfileApplier(
            profiles: () async => PerfProfiles.empty,
            display: no60,
            quick: q,
            overlay: _Overlay(log),
          ).enterHome();
          expect(log, isEmpty);

          final alreadyLow = _Display(
            log,
            refreshRate: 40,
            screenRates: [40, 60, 120],
          );
          await PerfProfileApplier(
            profiles: () async => PerfProfiles.empty,
            display: alreadyLow,
            quick: q,
            overlay: _Overlay(log),
          ).enterHome();
          expect(log, isEmpty);
        },
      );

      test('clamps home TDP to hardware range and never raises TDP', () async {
        final d = _Display(log);
        final q = _Quick(log)
          ..profile = 'custom'
          ..tdpRange = const TdpRange(min: 10, max: 30, current: 20);
        await PerfProfileApplier(
          profiles: () async => PerfProfiles.empty,
          display: d,
          quick: q,
          overlay: _Overlay(log),
        ).enterHome();
        expect(log, ['tdp:10']);

        // Already at 5 W: must not raise to 8 W.
        log.clear();
        q.tdpRange = const TdpRange(min: 4, max: 30, current: 5);
        await PerfProfileApplier(
          profiles: () async => PerfProfiles.empty,
          display: d,
          quick: q,
          overlay: _Overlay(log),
        ).enterHome();
        expect(log, isEmpty);
      });

      test('rolls back profile if TDP interface never appears', () async {
        final d = _Display(log);
        final q = _Quick(log)..late = 1000;
        final failed = await PerfProfileApplier(
          profiles: () async => PerfProfiles.empty,
          display: d,
          quick: q,
          overlay: _Overlay(log),
          delay: (_) async {},
        ).enterHome();
        expect(failed, [PerfField.tdpWatts]);
        expect(log, ['prof:custom', 'prof:balanced']);
        expect(q.profile, 'balanced');
      });

      test('leaves low-power profile untouched', () async {
        final d = _Display(log);
        final q = _Quick(log)
          ..availableProfiles = const ['low-power', 'balanced', 'custom']
          ..profile = 'low-power';
        await PerfProfileApplier(
          profiles: () async => PerfProfiles.empty,
          display: d,
          quick: q,
          overlay: _Overlay(log),
        ).enterHome();
        expect(log, isEmpty);
      });

      test('game launch restores home baseline before applying game profile '
          'or full power', () async {
        final d = _Display(log, refreshRate: 144, screenRates: [60, 144]);
        final q = _Quick(log);
        const currentProfiles = PerfProfiles(
          apps: {'g': GamePerfProfile(fpsLimit: 40, refreshRate: 120)},
        );
        final home = PerfProfileApplier(
          profiles: () async => currentProfiles,
          display: d,
          quick: q,
          overlay: _Overlay(log),
          delay: (_) async {},
        );

        await home.enterHome();
        expect(log, ['hz:60', 'fps:60', 'prof:custom', 'tdp:8']);

        // Game with no override gets full baseline restored (not 60 Hz / 8 W).
        log.clear();
        await home.apply('plain_game');
        expect(log, ['prof:balanced', 'fps:0', 'hz:144']);
        expect(home.isHomePowerSave, isFalse);

        // Returning to Home re-applies transient power-save.
        log.clear();
        await home.enterHome();
        expect(log, ['hz:60', 'fps:60', 'prof:custom', 'tdp:8']);
        expect(home.isHomePowerSave, isTrue);

        // Launching a game with override restores non-overridden home fields
        // and writes the game's refresh rate / FPS directly (no 144 Hz bounce).
        log.clear();
        await home.apply('g');
        expect(log, ['prof:balanced', 'fps:40', 'hz:120']);
        expect(home.appliedId, 'g');

        // Returning to Home from game applies home power-save directly without
        // bouncing back through 0 FPS / 144 Hz first.
        log.clear();
        await home.enterHome();
        expect(log, ['hz:60', 'fps:60', 'prof:custom', 'tdp:8']);
        expect(home.isHomePowerSave, isTrue);
        expect(home.appliedId, isNull);
      });

      test('returning to Home from a 60 Hz game skips 144 Hz bounce and still '
          'restores 144 Hz for a subsequent game', () async {
        final d = _Display(log, refreshRate: 144, screenRates: [60, 144]);
        final q = _Quick(log);
        const currentProfiles = PerfProfiles(
          apps: {'g60': GamePerfProfile(fpsLimit: 60, refreshRate: 60)},
        );
        final home = PerfProfileApplier(
          profiles: () async => currentProfiles,
          display: d,
          quick: q,
          overlay: _Overlay(log),
          delay: (_) async {},
        );

        await home.enterHome();
        log.clear();
        await home.apply('g60');
        expect(log, ['prof:balanced', 'fps:60', 'hz:60']);

        // Simulate gamescope reflecting the 60 Hz / 60 FPS state.
        d
          ..refreshRate = 60
          ..fpsLimit = 60;
        log.clear();
        await home.enterHome();
        expect(log, ['prof:custom', 'tdp:8']);

        // Launching a game with no refresh override still restores 144 Hz.
        log.clear();
        await home.apply('plain_game');
        expect(log, ['prof:balanced', 'fps:0', 'hz:144']);
      });

      test('manual tweak on Home prevents fighting the user until next Home '
          'return', () async {
        final d = _Display(log, refreshRate: 144, screenRates: [60, 144]);
        final q = _Quick(log);
        var currentProfiles = PerfProfiles.empty;
        final home = PerfProfileApplier(
          profiles: () async => currentProfiles,
          display: d,
          quick: q,
          overlay: _Overlay(log),
          delay: (_) async {},
        );

        await home.enterHome();
        expect(log, ['hz:60', 'fps:60', 'prof:custom', 'tdp:8']);

        // User tweaks TDP on Home to 18 W.
        currentProfiles = const PerfProfiles(
          global: GamePerfProfile(performanceProfile: 'custom', tdpWatts: 18),
        );
        home.markTouched(PerfField.performanceProfile);
        home.markTouched(PerfField.tdpWatts);

        // Duplicate enterHome must not re-cap TDP to 8 W.
        log.clear();
        await home.enterHome();
        expect(log, isEmpty);

        // Launching a game only restores untouched refreshRate & fpsLimit (leaves TDP).
        await home.apply('g');
        expect(log, ['fps:0', 'hz:144', 'prof:custom', 'tdp:18']);

        // Returning to Home after the game clears the override.
        log.clear();
        await home.enterHome();
        expect(home.isHomePowerSave, isTrue);
        expect(log, ['prof:custom', 'tdp:18', 'hz:60', 'fps:60', 'tdp:8']);
      });

      test(
        'begin restores home baseline before recording game baseline',
        () async {
          final d = _Display(log, refreshRate: 144, screenRates: [60, 144]);
          final q = _Quick(log);
          final home = PerfProfileApplier(
            profiles: () async => PerfProfiles.empty,
            display: d,
            quick: q,
            overlay: _Overlay(log),
            delay: (_) async {},
          );

          await home.enterHome();
          log.clear();
          await home.begin('g');
          expect(log, ['prof:balanced', 'fps:0', 'hz:144']);
          expect(home.appliedId, 'g');
          expect(home.isHomePowerSave, isFalse);
        },
      );

      test('unsupported hardware writes nothing', () async {
        final home = PerfProfileApplier(
          profiles: () async => PerfProfiles.empty,
          display: const UnsupportedDisplayPerf(),
          quick: const UnsupportedQuickSettings(),
          overlay: _Overlay(log),
        );
        final failed = await home.enterHome();
        expect(failed, isEmpty);
        expect(home.isHomePowerSave, isFalse);
      });
    });

    group('battery eco cap', () {
      test('lowers TDP, FPS limit (incl. 0) and refresh rate without mutating '
          'saved profiles, then restores on clearEcoCap', () async {
        final d = _Display(log, refreshRate: 144, screenRates: [60, 120, 144]);
        final q = _Quick(log);
        const saved = PerfProfiles(
          apps: {'g': GamePerfProfile(fpsLimit: 0, refreshRate: 144)},
        );
        final eco = PerfProfileApplier(
          profiles: () async => saved,
          display: d,
          quick: q,
          overlay: _Overlay(log),
          delay: (_) async {},
        );

        await eco.apply('g');
        log.clear();

        await eco.applyEcoCap(tdpWatts: 10, fpsLimit: 30);
        expect(eco.isEcoCapActive, isTrue);
        expect(log, ['hz:60', 'fps:30', 'prof:custom', 'tdp:10']);
        // Saved profile is untouched.
        expect(saved.apps['g']!.fpsLimit, 0);
        expect(saved.apps['g']!.refreshRate, 144);
        expect(saved.apps['g']!.tdpWatts, isNull);

        // Idempotent when called with the same cap.
        log.clear();
        await eco.applyEcoCap(tdpWatts: 10, fpsLimit: 30);
        expect(log, isEmpty);

        // Clearing restores pre-eco values.
        log.clear();
        await eco.clearEcoCap();
        expect(eco.isEcoCapActive, isFalse);
        expect(log, ['prof:balanced', 'fps:0', 'hz:144']);
      });

      test('never raises fields that are already more economical', () async {
        final d = _Display(log, refreshRate: 40, screenRates: [40, 60, 144])
          ..fpsLimit = 25;
        final q = _Quick(log)
          ..profile = 'custom'
          ..tdpRange = const TdpRange(min: 4, max: 30, current: 7);
        final eco = PerfProfileApplier(
          profiles: () async => const PerfProfiles(
            apps: {'g': GamePerfProfile(fpsLimit: 25, refreshRate: 40)},
          ),
          display: d,
          quick: q,
          overlay: _Overlay(log),
        );

        await eco.apply('g');
        log.clear();

        await eco.applyEcoCap(tdpWatts: 10, fpsLimit: 30);
        expect(log, isEmpty);

        await eco.clearEcoCap();
        expect(log, isEmpty);
      });

      test(
        'relaxing an active eco cap restores original values first',
        () async {
          final d = _Display(log, refreshRate: 144, screenRates: [60, 144])
            ..fpsLimit = 0;
          final q = _Quick(log)
            ..profile = 'custom'
            ..tdpRange = const TdpRange(min: 4, max: 30, current: 20);
          final eco = PerfProfileApplier(
            profiles: () async => const PerfProfiles(
              apps: {'g': GamePerfProfile(fpsLimit: 0, refreshRate: 144)},
            ),
            display: d,
            quick: q,
            overlay: _Overlay(log),
          );

          await eco.apply('g');
          await eco.applyEcoCap(tdpWatts: 10, fpsLimit: 30);
          log.clear();

          await eco.applyEcoCap(tdpWatts: 12, fpsLimit: 40);
          expect(log, [
            'tdp:20',
            'fps:0',
            'hz:144',
            'hz:60',
            'fps:40',
            'tdp:12',
          ]);
        },
      );

      test('manual override clears eco cap and triggers callback without '
          'reverting user tweak', () async {
        final d = _Display(log, refreshRate: 144, screenRates: [60, 144]);
        final q = _Quick(log);
        var overridden = 0;
        final eco = PerfProfileApplier(
          profiles: () async => const PerfProfiles(
            apps: {'g': GamePerfProfile(fpsLimit: 0, refreshRate: 144)},
          ),
          display: d,
          quick: q,
          overlay: _Overlay(log),
          delay: (_) async {},
        )..addEcoManualOverrideListener(() => overridden++);

        await eco.apply('g');
        await eco.applyEcoCap(tdpWatts: 10, fpsLimit: 30);
        expect(eco.isEcoCapActive, isTrue);

        // Non-capped field does not override.
        eco.markTouched(PerfField.sharpness);
        expect(overridden, 0);
        expect(eco.isEcoCapActive, isTrue);

        // Capped field triggers override once.
        log.clear();
        eco.markTouched(PerfField.tdpWatts);
        expect(overridden, 1);
        expect(eco.isEcoCapActive, isFalse);
        expect(log, isEmpty);

        // Clearing afterwards is a no-op.
        await eco.clearEcoCap();
        expect(log, isEmpty);
      });

      test('re-applies active eco cap on game launch, including games with '
          'no profile', () async {
        final d = _Display(log, refreshRate: 144, screenRates: [60, 144]);
        final q = _Quick(log);
        final eco = PerfProfileApplier(
          profiles: () async => PerfProfiles.empty,
          display: d,
          quick: q,
          overlay: _Overlay(log),
          delay: (_) async {},
        );

        await eco.applyEcoCap(tdpWatts: 10, fpsLimit: 30);
        expect(log, isEmpty);
        expect(eco.isEcoCapActive, isTrue);

        await eco.apply('plain_game');
        expect(eco.appliedId, 'plain_game');
        expect(log, ['hz:60', 'fps:30', 'prof:custom', 'tdp:10']);

        log.clear();
        await eco.clearEcoCap();
        expect(log, ['prof:balanced', 'fps:0', 'hz:144']);
      });
    });

    group('epp persistence', () {
      test('applies game epp and restores global/baseline on exit', () async {
        final epp = _Epp(log, current: 'default');
        profiles = const PerfProfiles(
          global: GamePerfProfile(epp: 'balance_power'),
          apps: {'g': GamePerfProfile(epp: 'performance')},
        );
        final withEpp = PerfProfileApplier(
          profiles: () async => profiles,
          display: display,
          quick: _Quick(log),
          overlay: _Overlay(log),
          epp: epp,
        );

        await withEpp.apply('g');
        expect(log, ['epp:performance']);
        expect(epp.current, 'performance');

        log.clear();
        await withEpp.restore();
        expect(log, ['epp:balance_power']);
        expect(epp.current, 'balance_power');

        // Without global epp, restores hardware baseline.
        profiles = const PerfProfiles(
          apps: {'g': GamePerfProfile(epp: 'performance')},
        );
        epp.current = 'default';
        log.clear();
        await withEpp.apply('g');
        expect(log, ['epp:performance']);
        log.clear();
        await withEpp.restore();
        expect(log, ['epp:default']);
      });

      test('reports failed epp write without blocking other fields', () async {
        final epp = _Epp(log)..failWrite = true;
        profiles = const PerfProfiles(
          apps: {'g': GamePerfProfile(epp: 'performance', fpsLimit: 40)},
        );
        final withEpp = PerfProfileApplier(
          profiles: () async => profiles,
          display: display,
          quick: _Quick(log),
          overlay: _Overlay(log),
          epp: epp,
        );

        final failed = await withEpp.apply('g');
        expect(failed, [PerfField.epp]);
        expect(log, ['fps:40']);
      });
    });

    group('startup global restore', () {
      test(
        'restores CPU boost, SMT, CPU cores and EPP on boot before enterHome',
        () async {
          final quick = _Quick(log)
            ..cpuBoost = true
            ..smtEnabled = true
            ..cpuCores = const CpuCoresRange(min: 2, max: 16, current: 16);
          final epp = _Epp(log);
          profiles = const PerfProfiles(
            global: GamePerfProfile(
              cpuBoost: false,
              smtEnabled: false,
              cpuCores: 8,
              epp: 'power',
              tdpWatts: 20,
              performanceProfile: 'custom',
            ),
          );
          final startupApplier = PerfProfileApplier(
            profiles: () async => profiles,
            display: display,
            quick: quick,
            overlay: _Overlay(log),
            epp: epp,
            delay: (_) async {},
          );

          final failed = await startupApplier.applyGlobalOnStartup();
          expect(failed, isEmpty);
          // SMT before cores; 20 W TDP skipped so enterHome caps cleanly to 8 W.
          expect(log, ['boost:false', 'smt:false', 'cores:8', 'epp:power']);
        },
      );

      test('retries transient cold-boot failures on startup', () async {
        final quick = _FlakyCpuQuick(log, failBoostCount: 1)
          ..cpuBoost = true
          ..cpuCores = const CpuCoresRange(min: 2, max: 16, current: 16);
        profiles = const PerfProfiles(
          global: GamePerfProfile(cpuBoost: false, cpuCores: 6),
        );
        final startupApplier = PerfProfileApplier(
          profiles: () async => profiles,
          display: display,
          quick: quick,
          overlay: _Overlay(log),
          delay: (_) async {},
        );

        final failed = await startupApplier.applyGlobalOnStartup();
        expect(failed, isEmpty);
        expect(log, ['cores:6', 'boost:false']);
      });
    });
  });
}

class _FlakyCpuQuick extends _Quick {
  _FlakyCpuQuick(super.log, {required this.failBoostCount});

  int failBoostCount;

  @override
  Future<void> setCpuBoost({required bool enabled}) async {
    if (failBoostCount > 0) {
      failBoostCount--;
      throw const QuickSettingsException(
        QuickSetting.cpuBoost,
        'PowerStation starting',
      );
    }
    return super.setCpuBoost(enabled: enabled);
  }
}
