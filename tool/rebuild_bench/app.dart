// The launcher with a simulated pad and a rebuild counter, playing one part of
// a scenario. Started by `run.dart`; not meant to be run on a desktop session.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/main.dart';
import 'package:switch_launcher/src/app/launcher_views.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/features/audio/application/sound_player.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/dock_action.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_snapshot.dart';
import 'package:switch_launcher/src/providers/audio_providers.dart';
import 'package:switch_launcher/src/providers/bootstrap.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/logging/launcher_logging.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final environment = Platform.environment;
  LauncherLogging.install(environment: environment);
  final pad = _Pad();
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      // Never started: silent.
      soundEffectsProvider.overrideWithValue(
        SoundEffects(output: platformSoundOutput()),
      ),
      inputPlumberPresentProvider.overrideWithValue(false),
      inputServiceProvider.overrideWithValue(pad),
    ],
  );
  final counter = _RebuildCounter(
    File(environment['BENCH_WIDGETS']!).readAsLinesSync().toSet(),
  )..attach();
  runWidget(
    UncontrolledProviderScope(
      container: container,
      child: const LauncherViewsRoot(child: LauncherApp()),
    ),
  );
  final bench = _Bench(container, pad, counter);
  unawaited(
    bench
        .play(environment['BENCH_PART']!)
        .then((steps) {
          File(
            environment['BENCH_RESULT']!,
          ).writeAsStringSync(jsonEncode(steps));
          exit(0);
        })
        .catchError((Object error, StackTrace stack) {
          stderr.writeln('bench failed: $error\n$stack');
          exit(1);
        }),
  );
}

/// Grants the isolation the Guide menu asks for: there is no device to grab.
class _Pad extends ManualInputService {
  @override
  Future<InputIsolationResult> acquireIsolation({
    InputIsolationRequirements requirements =
        const InputIsolationRequirements(),
    Duration timeout = const Duration(seconds: 2),
  }) async => const InputIsolationResult(
    code: InputIsolationResultCode.acquired,
    state: InputIsolationState.acquired,
    generation: 1,
  );
}

/// Rebuilds of the widgets named in [widgets], by the widget that caused them.
class _RebuildCounter {
  _RebuildCounter(this.widgets);

  final Set<String> widgets;

  int frames = 0;
  int rebuilds = 0;

  /// Rebuilds after which everything under the widget is configured as before.
  int unchanged = 0;

  /// Cause → widgets rebuilt under it.
  final causes = <String, Map<String, int>>{};

  final _lastWidget = Expando<Widget>();
  final _causeThisFrame = <Element, String>{};
  final _toCompare = <(Element, String)>[];

  void attach() {
    debugOnRebuildDirtyWidget = _onRebuild;
    SchedulerBinding.instance.addPersistentFrameCallback((_) {
      frames++;
      for (final (element, before) in _toCompare) {
        if (element.mounted && _describe(element) == before) unchanged++;
      }
      _toCompare.clear();
      _causeThisFrame.clear();
    });
  }

  void reset() {
    frames = rebuilds = unchanged = 0;
    causes.clear();
  }

  // The flag Flutter passes is only kept up to date when it also prints the
  // rebuilds, so first builds are recognised by hand.
  void _onRebuild(Element element, bool _) {
    final last = _lastWidget[element];
    _lastWidget[element] = element.widget;
    if (last == null) return;
    // The same widget instance: the element asked for it (provider, setState,
    // inherited widget). Another one: a rebuilt ancestor imposed it.
    String? cause;
    if (!identical(last, element.widget)) {
      element.visitAncestorElements((ancestor) {
        cause = _causeThisFrame[ancestor];
        return cause == null;
      });
    }
    final name = _name(element);
    final ours = widgets.contains(name);
    final by = _causeThisFrame[element] = cause ?? name;
    if (!ours) return;
    rebuilds++;
    final below = causes[by] ??= {};
    if (cause != null) below[name] = (below[name] ?? 0) + 1;
    _toCompare.add((element, _describe(element)));
  }

  static String _name(Element element) =>
      '${element.widget.runtimeType}'.split('<').first;

  static final _identity = RegExp('#[0-9a-f]{5}');

  /// The configuration of every widget under [root].
  static String _describe(Element root) {
    final text = StringBuffer();
    void walk(Element element) {
      final properties = DiagnosticPropertiesBuilder();
      element.widget.debugFillProperties(properties);
      text
        ..write(element.widget.runtimeType)
        ..write(properties.properties)
        ..write('(');
      element.visitChildren(walk);
      text.write(')');
    }

    root.visitChildren(walk);
    return '$text'.replaceAll(_identity, '');
  }
}

class _Bench {
  _Bench(this._container, this._pad, this._counter);

  final ProviderContainer _container;
  final _Pad _pad;
  final _RebuildCounter _counter;
  final _steps = <Map<String, Object?>>[];

  Future<List<Map<String, Object?>>> play(String part) async {
    await _wait(1000);
    await _container.read(bootstrapProvider.future);
    await _wait(3000);
    await switch (part) {
      'home' => _home(),
      'pages' => _pages(),
      'app' => _app(),
      _ => throw ArgumentError.value(part, 'part'),
    };
    return _steps;
  }

  /// Numbers from a scenario that went elsewhere would mislead.
  void _expect(String what, {required bool reached}) {
    if (!reached) throw StateError('expected $what, got: ${_state()}');
  }

  bool get _onScreen => _container.read(applicationOnScreenProvider);
  GuideSessionState? get _guide =>
      switch (_container.read(lifecycleSnapshotProvider).value) {
        null => null,
        FollowedSession(:final guideState) => guideState,
        NoSession() || PendingLaunch() => GuideSessionState.closed,
      };
  ShellMode get _mode => _container.read(shellControllerProvider);

  Future<void> _home() async {
    // Longer than the focus pulse and the status polling.
    await _step('home, idle', () {}, ms: 10000);
    await _press('home, right', NavKey.right);
    await _press('home, right again', NavKey.right);
    _expect(
      'the third tile',
      reached: _container.read(focusProvider).tileIndex == 2,
    );
    await _press('home, left', NavKey.left);
    await _press('home, down to the dock', NavKey.down);
    await _press('home, back up', NavKey.up);
    await _press('favourite added or removed', NavKey.y, ms: 1500);
    await _press('favourite put back', NavKey.y, ms: 1500);
    await _press('options, open', NavKey.x);
    await _press('options, down', NavKey.down);
    await _press('options, close', NavKey.b);
    await _press('quick menu, open', NavKey.quickMenu, ms: 2000);
    await _step('quick menu, idle', () {}, ms: 6000);
    await _press('quick menu, down', NavKey.down);
    await _press('quick menu, down again', NavKey.down);
    await _press('quick menu, close', NavKey.b);
  }

  Future<void> _pages() async {
    await _toDock(DockAction.controllers);
    await _press('dock, right', NavKey.right);
    await _press('dock, left', NavKey.left);
    await _press('controllers, open', NavKey.a, ms: 1500);
    _expect('the controllers', reached: _mode == ShellMode.controllers);
    await _step('controllers, idle', () {}, ms: 6000);
    await _press('controllers, close', NavKey.b, ms: 1500);
    await _toDock(DockAction.settings);
    await _press('settings, open', NavKey.a, ms: 1500);
    _expect('the settings', reached: _mode == ShellMode.settings);
    await _step('settings, idle', () {}, ms: 6000);
    for (var i = 1; i <= 7; i++) {
      await _press('settings, next category $i', NavKey.down);
    }
    for (var i = 1; i <= 6; i++) {
      await _key(NavKey.up);
      await _wait(300);
    }
    await _press('settings, into the rows', NavKey.right);
    await _press('settings, next row', NavKey.down);
    await _press('settings, next row again', NavKey.down);
    await _press('settings, back to the categories', NavKey.b);
    await _press('settings, close', NavKey.b, ms: 1500);
  }

  Future<void> _app() async {
    await _press('application, start', NavKey.a, ms: 5000);
    _expect('an application on screen', reached: _onScreen);
    await _step('application on screen', () {}, ms: 8000);
    await _step(
      'Guide, open',
      () => _pad.sendBinding(_pad.bindings.first),
      ms: 2000,
    );
    _expect('the Guide menu', reached: _guide == GuideSessionState.open);
    await _step('Guide, idle', () {}, ms: 6000);
    await _press('Guide, down', NavKey.down);
    await _press('Guide, back to the application', NavKey.b, ms: 2000);
    _expect('the application back on screen', reached: _onScreen);
    await _press('quick menu in game, open', NavKey.quickMenu, ms: 2000);
    await _step('quick menu in game, idle', () {}, ms: 6000);
    await _press('quick menu in game, down', NavKey.down);
    await _press('quick menu in game, close', NavKey.b, ms: 1500);
    await _step(
      'application exits',
      () => Process.run('pkill', ['-f', 'app-id=rebuild-bench-']),
      ms: 3000,
    );
    _expect('the home', reached: !_onScreen);
    await _step('home, idle after it', () {}, ms: 6000);
  }

  Future<void> _press(String label, NavKey key, {int ms = 700}) =>
      _step(label, () => _key(key), ms: ms);

  Future<void> _step(
    String label,
    FutureOr<void> Function() action, {
    required int ms,
  }) async {
    _counter.reset();
    await action();
    await _wait(ms);
    int size(Map<String, int> below) => below.values.fold(0, (a, b) => a + b);
    final causes = _counter.causes.entries.toList()
      ..sort((a, b) => size(b.value).compareTo(size(a.value)));
    _steps.add({
      'step': label,
      'state': _state(),
      'frames': _counter.frames,
      'rebuilds': _counter.rebuilds,
      'unchanged': _counter.unchanged,
      'causes': [
        for (final MapEntry(:key, :value) in causes)
          {'widget': key, 'below': Map.of(value)},
      ],
    });
  }

  /// Where the launcher is, to see at a glance that the scenario was followed.
  String _state() {
    final session = _container.read(lifecycleSnapshotProvider).value;
    final focus = _container.read(focusProvider);
    return [
      _mode.name,
      if (focus.isTilesRegion)
        '${focus.currentSection?.name} ${focus.tileIndex + 1}'
      else
        focus.selectedDock.name,
      if (_container.read(modalProvider) case final modal?)
        '${modal.runtimeType}',
      if (session?.applicationOnScreen ?? false) 'application',
      if (_guide case final guide?) 'guide ${guide.name}',
    ].join(', ');
  }

  Future<void> _key(NavKey key) async {
    _pad.sendKey(key);
    await _wait(30);
    _pad.sendKey(key, pressed: false);
  }

  Future<void> _toDock(DockAction action) async {
    for (var i = 0; i < 20; i++) {
      final focus = _container.read(focusProvider);
      final target = focus.dock.indexOf(action);
      if (focus.isDockRegion && focus.dockIndex == target) return;
      await _key(
        !focus.isDockRegion
            ? NavKey.down
            : focus.dockIndex < target
            ? NavKey.right
            : NavKey.left,
      );
      await _wait(250);
    }
    throw StateError('dock button ${action.name} not reached');
  }

  static Future<void> _wait(int ms) =>
      Future<void>.delayed(Duration(milliseconds: ms));
}
