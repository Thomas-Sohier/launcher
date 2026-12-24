// What the shell does as the lifecycle moves a session along.

import 'dart:async';

import 'package:switch_launcher/src/app/shell/input/quick_menu_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/home/application/launch_profile_latch.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_controller_port.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';

/// Fed by the controller's own `onState` stream, never through a provider
/// subscription: Riverpod pauses a provider no widget watches, and a launch
/// would be missed.
class SessionFollower extends ShellInput {
  SessionFollower(super.ref, this.quickMenu)
    : _history = ref.read(launchHistoryProvider.notifier),
      _playTime = ref.read(playTimeProvider.notifier);

  final QuickMenuInput quickMenu;
  final LaunchHistoryNotifier _history;
  final PlayTimeNotifier _playTime;

  /// The subscriptions to cancel with the shell's.
  List<StreamSubscription<dynamic>> follow(LifecycleControllerPort ctrl) => [
    // Orders the home rows by last launch.
    ctrl.onState.listen((_) => _history.observe(ctrl.snapshot)),
    // Counts the time played.
    ctrl.onState.listen(
      (_) => _playTime.observe(
        ctrl.snapshot,
        menuOverApplication:
            ctrl.active?.entry.launchSpec.profile == AppProfile.realtime,
      ),
    ),
    // Applies the game's performance profile while it runs.
    ctrl.onState.listen((_) => _applyPerfProfile(ctrl.snapshot)),
    // Applies the game's controller profile while it runs.
    ctrl.onState.listen((_) => _applyControllerProfile(ctrl.snapshot)),
    // Opens the game profile asked for during the launch.
    ctrl.onState.listen((_) => _followProfileLatch(ctrl.snapshot)),
  ];

  /// `running`/`resuming` apply the game's profile; the end of the session
  /// restores it and enters transient home power-save. Best effort.
  void _applyPerfProfile(LifecycleSnapshot snapshot) {
    final applier = ref.read(perfProfileApplierProvider);
    if (snapshot.state.isTerminal) {
      unawaited(applier.enterHome());
    } else if (lifecycle?.guideState != GuideSessionState.retained &&
        (snapshot.state == LifecycleState.running ||
            snapshot.state == LifecycleState.resuming)) {
      unawaited(applier.apply(snapshot.applicationId));
    }
  }

  /// `running`/`resuming` apply the game's controller profile once; overlay
  /// state transitions (`acquiring`/`open`/`returning` or quick menu) must not
  /// reload InputPlumber's YAML profile right in the middle of isolation.
  /// The end of the session restores the global target and paddle mappings.
  void _applyControllerProfile(LifecycleSnapshot snapshot) {
    final applier = ref.read(controllerProfileApplierProvider);
    if (snapshot.state.isTerminal) {
      unawaited(applier.restoreHome());
    } else if (snapshot.guideState == GuideSessionState.closed &&
        !(lifecycle?.quickMenuOpen ?? false) &&
        (snapshot.state == LifecycleState.running ||
            snapshot.state == LifecycleState.resuming)) {
      unawaited(applier.apply(snapshot.applicationId));
    }
  }

  /// Keeps the latched request while its game is starting, honours it once it
  /// runs, and drops it when the launch ends any other way.
  void _followProfileLatch(LifecycleSnapshot snapshot) {
    final latched = ref.read(launchProfileLatchProvider);
    if (latched == null) return;
    final same = snapshot.applicationId == latched;
    final starting =
        snapshot.state == LifecycleState.starting ||
        (snapshot.state == LifecycleState.stopped && snapshot.launching);
    if (same && starting) return;
    ref.read(launchProfileLatchProvider.notifier).drop();
    if (same && snapshot.state == LifecycleState.running) {
      quickMenu.openOnProfile();
    }
  }
}
