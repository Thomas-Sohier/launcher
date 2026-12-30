// What the shell does as the lifecycle moves a session along.

import 'dart:async';

import 'package:switch_launcher/src/app/auto_tdp_controller.dart';
import 'package:switch_launcher/src/app/game_tuner.dart';
import 'package:switch_launcher/src/app/shell/input/quick_menu_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/energy/application/energy_log.dart';
import 'package:switch_launcher/src/features/home/application/launch_profile_latch.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_controller_port.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/game_resolution_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';

/// Fed by the controller's own `onState` stream, never through a provider
/// subscription: Riverpod pauses a provider no widget watches, and a launch
/// would be missed.
class SessionFollower extends ShellInput {
  SessionFollower(super.ref, this.quickMenu)
    : _history = ref.read(launchHistoryProvider.notifier),
      _playTime = ref.read(playTimeProvider.notifier),
      _energy = ref.read(energyLogProvider.notifier),
      _tuner = ref.read(gameTunerProvider.notifier),
      _autoTdp = ref.read(autoTdpControllerProvider.notifier);

  final QuickMenuInput quickMenu;
  final LaunchHistoryNotifier _history;
  final PlayTimeNotifier _playTime;
  final EnergyLogNotifier _energy;
  final GameTuner _tuner;
  final AutoTdpController _autoTdp;

  /// The subscriptions to cancel with the shell's.
  List<StreamSubscription<dynamic>> follow(LifecycleControllerPort ctrl) => [
    ctrl.onState.listen((_) => _onSnapshot(ctrl)),
  ];

  void _onSnapshot(LifecycleControllerPort ctrl) {
    final snapshot = ctrl.snapshot;
    // 1. Orders the home rows by last launch.
    _history.observe(snapshot);
    // 2. Counts the time played and the power drawn meanwhile.
    final menuOverApplication =
        ctrl.active?.entry.launchSpec.profile == AppProfile.realtime;
    _playTime.observe(snapshot, menuOverApplication: menuOverApplication);
    _energy.observe(snapshot, menuOverApplication: menuOverApplication);
    // 3. Applies the game's performance profile while it runs.
    _applyPerfProfile(snapshot);
    _tuner.observe(snapshot, menuOverApplication: menuOverApplication);
    _autoTdp.observe(snapshot);
    // 4. Applies the game's controller profile while it runs.
    _applyControllerProfile(snapshot);
    // 5. Holds the render resolution against the Steam client, then clears
    // enhancement session tracking and gives the screen's back at the end.
    _holdResolution(snapshot);
    _clearIfEnded(snapshot);
    // 6. Opens the game profile asked for during the launch.
    _followProfileLatch(snapshot);
  }

  void _holdResolution(LifecycleSnapshot snapshot) {
    if (snapshot case FollowedSession(state: LifecycleState.starting)) {
      unawaited(ref.read(gameResolutionSessionProvider).gameStarted());
    }
  }

  void _clearIfEnded(LifecycleSnapshot snapshot) {
    final ended = switch (snapshot) {
      NoSession() => true,
      PendingLaunch() => false,
      FollowedSession(:final state) => state.isTerminal,
    };
    if (!ended) return;
    ref.read(enhancementSessionProvider).clear();
    unawaited(ref.read(gameResolutionSessionProvider).end());
  }

  /// `running`/`resuming` apply the game's profile; the end of the session
  /// restores it and enters transient home power-save. Best effort.
  void _applyPerfProfile(LifecycleSnapshot snapshot) {
    final applier = ref.read(perfProfileApplierProvider);
    switch (snapshot) {
      // A launch still waiting for its process keeps the home's profile.
      case NoSession() || PendingLaunch():
        unawaited(applier.enterHome(gameEnded: true));
      case FollowedSession(:final state) when state.isTerminal:
        unawaited(applier.enterHome(gameEnded: true));
      case FollowedSession(:final state, :final applicationId):
        if (lifecycle?.guideState != GuideSessionState.retained &&
            (state == LifecycleState.running ||
                state == LifecycleState.resuming)) {
          unawaited(applier.apply(applicationId));
        }
    }
  }

  /// `running`/`resuming` apply the game's controller profile once; overlay
  /// state transitions (`acquiring`/`open`/`returning` or quick menu) must not
  /// reload InputPlumber's YAML profile right in the middle of isolation.
  /// The end of the session restores the global target and paddle mappings.
  void _applyControllerProfile(LifecycleSnapshot snapshot) {
    final applier = ref.read(controllerProfileApplierProvider);
    switch (snapshot) {
      // A launch still waiting for its process: nothing of a game applies yet.
      case NoSession() || PendingLaunch():
        unawaited(applier.restoreHome());
      case FollowedSession(:final state) when state.isTerminal:
        unawaited(applier.restoreHome());
      case FollowedSession(
        :final state,
        :final guideState,
        :final applicationId,
      ):
        if (guideState == GuideSessionState.closed &&
            !(lifecycle?.quickMenuOpen ?? false) &&
            (state == LifecycleState.running ||
                state == LifecycleState.resuming)) {
          unawaited(applier.apply(applicationId));
        }
    }
  }

  /// Keeps the latched request while its game is starting, honours it once it
  /// runs, and drops it when the launch ends any other way.
  void _followProfileLatch(LifecycleSnapshot snapshot) {
    final latched = ref.read(launchProfileLatchProvider);
    if (latched == null) return;
    final same = snapshot.applicationId == latched;
    final starting = switch (snapshot) {
      NoSession() => false,
      PendingLaunch() => true,
      FollowedSession(:final state) => state == LifecycleState.starting,
    };
    if (same && starting) return;
    ref.read(launchProfileLatchProvider.notifier).drop();
    if (same &&
        snapshot is FollowedSession &&
        snapshot.state == LifecycleState.running) {
      quickMenu.openOnProfile();
    }
  }
}
