// The slow frame report: aggregation on made-up timings, then the thin wiring
// to the engine and to the shell state.

import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:switch_launcher/src/app/frame_monitor.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/diagnostics/frame_stats.dart';

const _budget = Duration(milliseconds: 10);

FrameSample _frame(
  int number, {
  int? at,
  int build = 2000,
  int raster = 3000,
}) => (
  number: number,
  start: Duration(milliseconds: at ?? number * 10),
  build: Duration(microseconds: build),
  raster: Duration(microseconds: raster),
);

void main() {
  late List<FrameSummary> reports;
  late FrameStats stats;
  setUp(() {
    reports = [];
    stats = FrameStats(report: reports.add);
  });

  test('the budget follows the display, 60 Hz when it says nothing', () {
    expect(frameBudget(144).inMicroseconds, 6944);
    expect(frameBudget(60).inMicroseconds, 16667);
    for (final absurd in [0.0, -1.0, 5.0, 5000.0, double.nan]) {
      expect(frameBudget(absurd), frameBudget(60), reason: '$absurd');
    }
  });

  test('counts, p95 and worst, build and raster apart', () {
    for (var i = 0; i < 100; i++) {
      stats.add(
        _frame(
          i,
          // Three slow builds, one slow raster, one frame slow in both.
          build: i < 3 || i == 50 ? 12000 : 2000,
          raster: i == 7 || i == 50 ? 150000 : 3000,
        ),
        _budget,
      );
    }
    expect(reports, isEmpty);
    stats.flush();
    final summary = reports.single;
    expect(summary.frames, 100);
    expect(summary.overBudget, 5);
    expect(summary.build.p95, const Duration(microseconds: 2250));
    expect(summary.build.worst, const Duration(milliseconds: 12));
    expect(summary.raster.p95, const Duration(microseconds: 3250));
    expect(summary.raster.worst, const Duration(milliseconds: 150));
    expect(
      '$summary',
      'home: 100 frames in 1.0 s at 100 Hz (budget 10.0 ms), 5 over | '
          'build p95 2.3 ms, worst 12.0 ms | raster p95 3.3 ms, worst 150.0 ms',
    );
  });

  test('a p95 beyond the histogram is the worst time', () {
    stats
      ..add(_frame(1, build: 200000), _budget)
      ..flush();
    expect(reports.single.build.p95, const Duration(milliseconds: 200));
  });

  test('a late timing stays with the screen that drew it', () {
    stats
      ..add(_frame(1), _budget)
      ..enter(FrameContext.settings, fromFrame: 4)
      // Reported after the change, drawn before it.
      ..add(_frame(3), _budget);
    expect(reports, isEmpty);
    stats.add(_frame(4), _budget);
    expect(reports.single.context, FrameContext.home);
    expect(reports.single.frames, 2);
    stats.flush();
    expect(reports.last.context, FrameContext.settings);
    expect(reports.last.frames, 1);
  });

  test('a long activity is cut every window, and nothing is empty', () {
    stats.flush();
    for (var second = 0; second <= 65; second++) {
      stats.add(_frame(second, at: second * 1000), _budget);
    }
    expect(reports.map((r) => r.frames), [30, 30]);
    stats
      ..flush()
      ..flush();
    expect(reports.map((r) => r.frames), [30, 30, 6]);
  });

  test('frames on a new budget are counted apart', () {
    stats
      ..add(_frame(1), _budget)
      ..add(_frame(2), frameBudget(60));
    expect(reports.single.budget, _budget);
  });

  testWidgets('the screen is read from the lifecycle', (tester) async {
    FrameContext of({required bool launching, required LifecycleState state}) {
      final container = ProviderContainer(
        overrides: [
          appControllerProvider.overrideWithValue(null),
          lifecycleSnapshotProvider.overrideWithValue(
            AsyncData(
              LifecycleSnapshot(
                state: state,
                applicationId: 'a',
                title: 'A',
                launching: launching,
              ),
            ),
          ),
        ],
      );
      final context = container.read(frameContextProvider);
      container.dispose();
      return context;
    }

    expect(
      of(launching: true, state: LifecycleState.starting),
      FrameContext.launch,
    );
    expect(
      of(launching: false, state: LifecycleState.running),
      FrameContext.game,
    );
    expect(
      of(launching: false, state: LifecycleState.paused),
      FrameContext.home,
    );
    await tester.pump();
  });

  testWidgets('the engine timings reach the log when slow', (tester) async {
    final lines = <String>[];
    final level = Logger.root.level;
    Logger.root.level = Level.INFO;
    final subscription = Logger.root.onRecord
        .where((record) => record.loggerName == 'frames')
        .listen((record) => lines.add(record.message));
    addTearDown(() {
      Logger.root.level = level;
      return subscription.cancel();
    });
    final container = ProviderContainer(
      overrides: [
        lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
        appControllerProvider.overrideWithValue(null),
      ],
    );
    container.read(frameMonitorProvider);
    expect(container.read(frameContextProvider), FrameContext.home);
    tester.binding.platformDispatcher.onReportTimings!([
      FrameTiming(
        vsyncStart: 0,
        buildStart: 0,
        buildFinish: 100000,
        rasterStart: 100000,
        rasterFinish: 101000,
        rasterFinishWallTime: 101000,
        frameNumber: 1000,
      ),
    ]);
    expect(lines, isEmpty);
    container.dispose();
    await tester.pump();
    expect(lines.single, startsWith('home: 1 frames'));
    expect(lines.single, contains('1 over'));
  });

  testWidgets('the budget is the rate the screen really runs at', (
    tester,
  ) async {
    final lines = <String>[];
    final level = Logger.root.level;
    Logger.root.level = Level.FINE;
    final subscription = Logger.root.onRecord
        .where((record) => record.loggerName == 'frames')
        .listen((record) => lines.add(record.message));
    addTearDown(() {
      Logger.root.level = level;
      return subscription.cancel();
    });
    final display = _Display(48);
    final container = ProviderContainer(
      overrides: [
        lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
        appControllerProvider.overrideWithValue(null),
        displayPerfPortProvider.overrideWithValue(display),
      ],
    );
    final sub = container.listen(frameMonitorProvider, (_, _) {});
    addTearDown(sub.close);
    FrameTiming timing(int number, int startUs) => FrameTiming(
      vsyncStart: startUs,
      buildStart: startUs,
      buildFinish: startUs + 1000,
      rasterStart: startUs + 1000,
      rasterFinish: startUs + 19000,
      rasterFinishWallTime: startUs + 19000,
      frameNumber: number,
    );
    tester.binding.platformDispatcher.onReportTimings!([timing(1000, 0)]);
    await tester.pump();
    tester.binding.platformDispatcher.onReportTimings!([timing(1001, 20000)]);
    await tester.pump();
    expect(display.reads, 1, reason: 'cached within the same FrameContext');

    container.read(overlayProvider.notifier).show();
    container.read(frameContextProvider);
    tester.binding.platformDispatcher.onReportTimings!([timing(1002, 40000)]);
    await tester.pump();
    expect(display.reads, 2, reason: 're-read after FrameContext change');

    container.dispose();
    await tester.pump();
    expect(lines.first, contains('at 48 Hz'));
    expect(lines.first, contains('0 over'));
  });
}

class _Display extends UnsupportedDisplayPerf {
  _Display(this.rate);

  final int rate;
  int reads = 0;

  @override
  Future<int?> readActiveRate() async {
    reads++;
    return rate;
  }
}
