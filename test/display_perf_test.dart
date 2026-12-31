import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/display_perf/application/linux_display_perf.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/linux_perf_overlay.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/perf_overlay_port.dart';

class _X11 implements X11Session {
  final props = <String, List<int>>{};
  final writes = <(String, List<int>)>[];
  bool fail = false;
  bool closed = false;

  @override
  int get rootWindow => 42;
  @override
  Stream<X11Event> get events => const Stream.empty();
  @override
  Future<List<X11Window>> listWindows() async => const [];
  @override
  Future<List<int>?> readCardinals(int window, String property) async {
    expect(window, 42);
    if (fail) throw const X11Exception('boom');
    return props[property];
  }

  @override
  Future<void> writeCardinals(int w, String p, List<int> v) async {
    expect(w, 42);
    if (fail) throw const X11Exception('boom');
    writes.add((p, v));
    props[p] = v;
  }

  @override
  Future<bool> supportsKeyInjection() async => true;

  @override
  Future<void> sendKeysym(int keysym) async {}

  @override
  Future<void> close() async => closed = true;
}

void main() {
  group('LinuxDisplayPerf', () {
    late _X11 x11;
    late Map<String, String> files;
    late int opens;
    late List<String> commands;
    late int exitCode;

    Future<ProcessResult> run(String executable, List<String> args) async {
      commands.add([executable, ...args].join(' '));
      return ProcessResult(0, exitCode, '', 'no gamescope');
    }

    LinuxDisplayPerf make({String? vrs = '/tmp/vrs'}) => LinuxDisplayPerf(
      openSession: () async {
        opens++;
        return x11;
      },
      vrsConfigPath: vrs,
      writer: (p, c) async => files[p] = c,
      reader: (p) async => files[p],
      runner: run,
    );

    setUp(() {
      x11 = _X11();
      files = {};
      opens = 0;
      commands = [];
      exitCode = 0;
    });

    test('writes the documented atoms on the root window', () async {
      final p = make();
      await p.setFpsLimit(40);
      await p.setRefreshRate(144);
      await p.setScalingFilter(ScalingFilter.fsr);
      await p.setScalingMode(ScalingMode.integer);
      await p.setSharpness(99);
      await p.setAllowTearing(allow: true);
      expect(x11.writes.map((w) => '${w.$1}=${w.$2}').toList(), [
        'GAMESCOPE_FPS_LIMIT=[40]',
        'GAMESCOPE_DYNAMIC_REFRESH=[144]',
        'GAMESCOPE_NEW_SCALING_FILTER=[2]',
        'GAMESCOPE_NEW_SCALING_SCALER=[1]',
        'GAMESCOPE_SHARPNESS=[0]',
        'GAMESCOPE_ALLOW_TEARING=[1]',
      ]);
      expect(opens, 1, reason: 'one lazy session shared by all writes');
    });

    test(
      'reads back the state, absent atoms give gamescope defaults',
      () async {
        x11.props['GAMESCOPE_FPS_LIMIT'] = [60];
        x11.props['GAMESCOPE_ALLOW_TEARING'] = [0];
        x11.props['GAMESCOPE_NEW_SCALING_FILTER'] = [1];
        files['/tmp/vrs'] = '2x2\n';
        final s = await make().read();
        expect(s.fpsLimit, 60);
        expect(s.allowTearing, false);
        expect(s.scalingFilter, ScalingFilter.nearest);
        expect(s.refreshRate, 0);
        expect(s.scalingMode, ScalingMode.auto);
        expect(s.sharpness, 18);
        expect(s.vrs, VrsMode.x2);
      },
    );

    test('sharpness is flipped both ways: 20 is the sharpest', () async {
      final p = make();
      await p.setSharpness(15);
      expect(x11.props['GAMESCOPE_SHARPNESS'], [5]);
      expect((await p.read()).sharpness, 15);
      x11.props['GAMESCOPE_SHARPNESS'] = [0];
      expect((await p.read()).sharpness, 20);
    });

    test('the active rate is what gamescope reports, else unknown', () async {
      expect(await make().readActiveRate(), isNull);
      x11.props[LinuxDisplayPerf.activeRateAtom] = [60];
      expect(await make().readActiveRate(), 60);
      x11.fail = true;
      expect(await make().readActiveRate(), isNull);
    });

    test('an unreachable session reads as nothing', () async {
      final s = await LinuxDisplayPerf(
        openSession: () async => throw const X11Exception('no display'),
      ).read();
      expect(s.fpsLimit, isNull);
      expect(s.sharpness, isNull);
    });

    test('VRS goes through the file, null path means unsupported', () async {
      final p = make();
      await p.setVrs(VrsMode.x2);
      expect(files['/tmp/vrs'], '2x2');
      await p.setVrs(VrsMode.off);
      expect(files['/tmp/vrs'], '1x1');
      expect((await make(vrs: null).read()).vrs, isNull);
      await expectLater(
        make(vrs: null).setVrs(VrsMode.x2),
        throwsA(isA<DisplayPerfException>()),
      );
    });

    test('the frame limit goes through gamescopectl, 0 lifts it', () async {
      final p = make();
      await p.setFpsLimit(60);
      await p.setFpsLimit(0);
      expect(commands, [
        'gamescopectl debug_set_fps_limit 60',
        'gamescopectl debug_set_fps_limit 0',
      ]);
      expect((await p.read()).fpsLimit, 0);
    });

    test('a refused frame limit is reported and not read back', () async {
      exitCode = 1;
      final p = make();
      await expectLater(
        p.setFpsLimit(60),
        throwsA(
          isA<DisplayPerfException>().having(
            (e) => e.setting,
            'setting',
            DisplayPerfSetting.fpsLimit,
          ),
        ),
      );
      expect((await p.read()).fpsLimit, 0);
    });

    test('screen rates come from the arguments of gamescope', () async {
      expect((await make().read()).screenRates, isEmpty);
      x11.props['GAMESCOPE_PID'] = [7];
      expect((await make().read()).screenRates, isEmpty);
      files['/proc/7/cmdline'] =
          'gamescope\x00--custom-refresh-rates\x0060,144\x00--steam\x00';
      expect((await make().read()).screenRates, [60, 144]);
      // They describe the built-in panel only.
      x11.props['GAMESCOPE_DISPLAY_IS_EXTERNAL'] = [1];
      expect((await make().read()).screenRates, isEmpty);
    });

    test('X11 failure becomes a typed exception, reads degrade', () async {
      x11.fail = true;
      final p = make();
      await expectLater(
        p.setFpsLimit(30),
        throwsA(
          isA<DisplayPerfException>().having(
            (e) => e.setting,
            'setting',
            DisplayPerfSetting.fpsLimit,
          ),
        ),
      );
      expect((await p.read()).fpsLimit, isNull);
    });

    test('a failed open is retried, dispose closes the session', () async {
      var attempts = 0;
      final p = LinuxDisplayPerf(
        openSession: () async {
          if (attempts++ == 0) throw const X11Exception('no display');
          return x11;
        },
        runner: run,
      );
      await expectLater(
        p.setFpsLimit(30),
        throwsA(isA<DisplayPerfException>()),
      );
      await p.setFpsLimit(30);
      await p.dispose();
      expect(x11.closed, isTrue);
    });

    test('dispose without a session opens nothing', () async {
      await make().dispose();
      expect(opens, 0);
      expect(x11.closed, isFalse);
    });

    test('fallback fails cleanly', () async {
      const p = UnsupportedDisplayPerf();
      expect((await p.read()).fpsLimit, isNull);
      await expectLater(
        p.setFpsLimit(30),
        throwsA(isA<DisplayPerfException>()),
      );
    });
  });

  group('LinuxPerfOverlay', () {
    test('every level round-trips through the config file', () async {
      final files = <String, String>{};
      final p = LinuxPerfOverlay(
        configPath: '/tmp/mango',
        writer: (path, c) async => files[path] = c,
        reader: (path) async => files[path],
      );
      for (final level in PerfOverlayLevel.values) {
        await p.set(level);
        expect(await p.read(), level);
      }
      await p.set(PerfOverlayLevel.off);
      expect(files['/tmp/mango'], 'no_display\n');
    });

    test('no path or write failure surface as PerfOverlayException', () async {
      final none = LinuxPerfOverlay(configPath: null);
      expect(none.isAvailable, isFalse);
      expect(await none.read(), isNull);
      await expectLater(
        none.set(PerfOverlayLevel.fps),
        throwsA(isA<PerfOverlayException>()),
      );
      final broken = LinuxPerfOverlay(
        configPath: '/x',
        writer: (_, _) async => throw StateError('disk'),
      );
      await expectLater(
        broken.set(PerfOverlayLevel.fps),
        throwsA(isA<PerfOverlayException>()),
      );
      await expectLater(
        const UnsupportedPerfOverlay().set(PerfOverlayLevel.fps),
        throwsA(isA<PerfOverlayException>()),
      );
    });
  });
}
