import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/app/shell/input/quick_menu_input.dart';
import 'package:switch_launcher/src/app/shell/session_follower.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_applier.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';

import 'support/lifecycle_fakes.dart';

class _Applier implements PerfProfileApplier {
  final calls = <String>[];

  @override
  Future<List<PerfField>> apply(String appId) async {
    calls.add('apply:$appId');
    return const [];
  }

  @override
  Future<List<PerfField>> restore() async {
    calls.add('restore');
    return const [];
  }

  @override
  Future<List<PerfField>> enterHome() async {
    calls.add('enterHome');
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _History extends LaunchHistoryNotifier {
  @override
  Future<List<LaunchRecord>> build() async => const [];

  @override
  Future<void> observe(LifecycleSnapshot snapshot) async {}
}

class _Controller extends AppController {
  _Controller()
    : super(
        compositor: NoopCompositor(),
        process: NoProcessPort(),
        pausedStore: MemoryPausedSessionStore(),
        options: const LifecycleOptions(
          launchTimeout: Duration(milliseconds: 10),
          closeTimeout: Duration(milliseconds: 10),
        ),
      );

  final _states = StreamController<LifecycleState>.broadcast(sync: true);
  LifecycleState _state = LifecycleState.stopped;
  bool retained = false;

  void to(LifecycleState next) {
    _state = next;
    _states.add(next);
  }

  @override
  Stream<LifecycleState> get onState => _states.stream;
  @override
  GuideSessionState get guideState =>
      retained ? GuideSessionState.retained : GuideSessionState.closed;
  @override
  LifecycleSnapshot get snapshot => LifecycleSnapshot(
    state: _state,
    applicationId: 'steam:1',
    title: 'Hades',
  );
}

void main() {
  test('profile applied on running, restored once terminal, left alone '
      'while the session is retained', () {
    final ctrl = _Controller();
    final applier = _Applier();
    final follower = Provider(
      (ref) => SessionFollower(ref, QuickMenuInput(ref)),
    );
    final c = ProviderContainer(
      overrides: [
        appControllerProvider.overrideWithValue(ctrl),
        perfProfileApplierProvider.overrideWithValue(applier),
        launchHistoryProvider.overrideWith(_History.new),
      ],
    );
    addTearDown(c.dispose);
    addTearDown(ctrl.dispose);
    final subs = c.read(follower).follow(ctrl);
    addTearDown(() {
      for (final s in subs) {
        s.cancel();
      }
    });

    ctrl.to(LifecycleState.running);
    expect(applier.calls, ['apply:steam:1']);

    ctrl.retained = true;
    ctrl.to(LifecycleState.running);
    ctrl.to(LifecycleState.resuming);
    expect(applier.calls, ['apply:steam:1']);

    ctrl.to(LifecycleState.stopped);
    expect(applier.calls, ['apply:steam:1', 'enterHome']);
  });
}
