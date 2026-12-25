// Which application the player has in front of them, from the lifecycle stream.

import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';

/// Follows the snapshots one by one: a session left behind the launcher stays
/// away until the player returns to it.
class OnScreenApplication {
  bool _away = false;

  /// The application running on screen after [snapshot], null when none is.
  ///
  /// [menuOverApplication]: the Guide menu leaves the application running on
  /// screen (realtime stream) instead of covering it with the launcher.
  String? update(
    LifecycleSnapshot snapshot, {
    bool menuOverApplication = false,
  }) {
    switch (snapshot) {
      case FollowedSession(
            :final state,
            :final guideState,
            :final applicationId,
          )
          when !state.isTerminal:
        if (guideState == GuideSessionState.closed) {
          _away = false;
        } else if (guideState == GuideSessionState.retained ||
            (guideState == GuideSessionState.open && !menuOverApplication)) {
          _away = true;
        }
        return state == LifecycleState.running && !_away ? applicationId : null;
      case NoSession() || PendingLaunch() || FollowedSession():
        _away = false;
        return null;
    }
  }
}
