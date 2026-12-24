// Draws a moving menu in the main window and in the Guide window, shows and
// hides the latter, then covers the former for a few seconds and prints what
// each frame cost. Started by hand: docs/guide-window.md.

import 'dart:io';
import 'dart:ui';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/app/guide_window.dart';
import 'package:switch_launcher/src/app/launcher_binding.dart';

Future<void> main() async {
  LauncherBinding.ensureInitialized();
  final main = PlatformDispatcher.instance.implicitView!;
  // Moving from the start: the home paints between the creation of the Guide
  // window and its first picture, which is where a leftover context crashes.
  runWidget(View(view: main, child: const _Menu()));
  await Future<void>.delayed(const Duration(seconds: 1));

  const window = MethodChannelGuideWindowPlatform();
  final id = await window.create();
  final guide = PlatformDispatcher.instance.view(id: id)!;
  runWidget(
    ViewCollection(
      views: [
        View(view: main, child: const _Menu()),
        View(view: guide, child: const _Menu()),
      ],
    ),
  );
  await window.show();
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await window.hide();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await window.show();
  }
  await _reopenEmpty(window, main, guide);
  (WidgetsBinding.instance as CoveredMainView).mainViewCovered = true;
  await Future<void>.delayed(const Duration(seconds: 2));

  final frames = <FrameTiming>[];
  SchedulerBinding.instance.addTimingsCallback(frames.addAll);
  await Future<void>.delayed(const Duration(seconds: 6));
  final rasters = [for (final f in frames) f.rasterDuration.inMicroseconds]
    ..sort();
  String ms(double at) =>
      (rasters[(rasters.length * at).floor()] / 1000).toStringAsFixed(1);
  stdout.writeln(
    frames.length < 2
        ? 'BENCH no frame'
        : 'BENCH ${guide.physicalSize.width.round()}x'
              '${guide.physicalSize.height.round()} '
              'aboveApplicationsOnly=${await window.aboveApplicationsOnly()}: '
              '${_rate(frames).toStringAsFixed(1)} frames/s, '
              'raster median ${ms(.5)} ms, p95 ${ms(.95)} ms',
  );
  await stdout.flush();
  exit(0);
}

/// Frames per second between the first and the last one. The engine reports them
/// in batches: counting over the time waited would miss the last batch.
double _rate(List<FrameTiming> frames) {
  int start(FrameTiming frame) =>
      frame.timestampInMicroseconds(FramePhase.vsyncStart);
  return (frames.length - 1) * 1e6 / (start(frames.last) - start(frames.first));
}

/// Closes the menu, empties the window, then shows it again: nothing of the
/// menu may be left on screen. `run.sh` takes the picture at that moment.
Future<void> _reopenEmpty(
  GuideWindowPlatform window,
  FlutterView main,
  FlutterView guide,
) async {
  void mount(Widget content) => runWidget(
    ViewCollection(
      views: [
        View(
          view: main,
          child: const ColoredBox(color: Color(0xFF203040)),
        ),
        View(view: guide, child: content),
      ],
    ),
  );
  await window.hide();
  const empty = bool.fromEnvironment('BENCH_NO_TRACE')
      ? SizedBox.expand()
      : SurfaceTrace(child: SizedBox.expand());
  mount(empty);
  await Future<void>.delayed(const Duration(milliseconds: 500));
  await window.show();
  stdout.writeln('BENCH empty window shown');
  await stdout.flush();
  await Future<void>.delayed(const Duration(seconds: 2));
  mount(const _Menu());
}

class _Menu extends StatefulWidget {
  const _Menu();

  @override
  State<_Menu> createState() => _MenuState();
}

class _MenuState extends State<_Menu> with SingleTickerProviderStateMixin {
  late final _move = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: ColoredBox(
      color: const Color(0xB8000000),
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          width: MediaQuery.widthOf(context) * .4,
          color: const Color(0xFF2D2D2D),
          alignment: Alignment.topCenter,
          child: AnimatedBuilder(
            animation: _move,
            builder: (_, child) => Transform.translate(
              offset: Offset(0, _move.value * 600),
              child: child,
            ),
            child: Container(
              width: 400,
              height: 80,
              color: const Color(0xFF00C3E3),
              child: const Text('Menu'),
            ),
          ),
        ),
      ),
    ),
  );
}
