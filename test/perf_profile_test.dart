import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_applier.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

class _Display implements DisplayPerfPort {
  @override
  Future<int?> readActiveRate() async => null;

  _Display(this.log);
  final List<String> log;
  bool failFps = false;
  @override
  Future<DisplayPerfState> read() async => const DisplayPerfState(
    fpsLimit: 0,
    refreshRate: 60,
    sharpness: 5,
    allowTearing: false,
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
    profiles: const ['balanced', 'custom'],
    profile: profile,
    tdp: await _peek(),
    gpuClock: gpuClock,
  );
  GpuClockRange? gpuClock = const GpuClockRange(
    min: 800,
    max: 2700,
    current: 800,
    manual: false,
  );
  String profile = 'balanced';

  /// Relectures pendant lesquelles l'interface TDP n'est pas encore là.
  int late = 0;

  Future<TdpRange?> _peek() async => profile == 'custom' && late == 0
      ? const TdpRange(min: 4, max: 30, current: 15)
      : null;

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
  Future<void> setPerformanceProfile(String id) async {
    profile = id;
    log.add('prof:$id');
  }

  @override
  Future<void> setTdp(int w) async => log.add('tdp:$w');
  @override
  Future<void> setGpuClock(int? mhz) async => log.add('gpu:$mhz');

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

void main() {
  group('PerfProfiles', () {
    test('effective = global + override, nulls inherit', () {
      const p = PerfProfiles(
        global: GamePerfProfile(fpsLimit: 60, tdpWatts: 15),
        apps: {'steam:1': GamePerfProfile(fpsLimit: 30)},
      );
      final e = p.effectiveFor('steam:1');
      expect(e.fpsLimit, 30);
      expect(e.tdpWatts, 15);
      expect(p.effectiveFor('other').fpsLimit, 60);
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
        global: GamePerfProfile(fpsLimit: 60, scalingFilter: ScalingFilter.fsr),
        apps: {
          'games:/x': GamePerfProfile(
            vrs: VrsMode.x2,
            perfOverlayLevel: PerfOverlayLevel.fps,
            gpuClockMhz: 1200,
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
  });
}
