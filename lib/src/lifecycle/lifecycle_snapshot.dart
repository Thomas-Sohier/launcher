import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';

/// State of the launcher interface around an active application.
enum GuideSessionState { closed, acquiring, open, retained, returning, error }

/// Read-only lifecycle view consumed by UI observers. The getters here are the
/// questions that have an answer in every case.
@immutable
sealed class LifecycleSnapshot {
  const LifecycleSnapshot();

  /// Application awaited or followed; null without one.
  String? get applicationId => null;
  String? get title => null;

  /// The launch veil is up: from the A press (a Steam game may take minutes
  /// to start, with no process to follow yet) until the player comes back to
  /// the launcher (Guide, quick menu, exit, failure). Once the game draws it
  /// hides the launcher, so the veil only shows while the game is not on
  /// screen yet.
  bool get launching => false;

  /// The compositor shows the application, running or frozen, and not the
  /// launcher. A menu may be drawn above it.
  bool get applicationInFront => false;

  /// The application owns the screen: nothing of the launcher is visible,
  /// except a quick menu opened above it.
  bool get applicationOnScreen => false;
}

/// Nothing launched.
final class NoSession extends LifecycleSnapshot {
  const NoSession();

  @override
  bool operator ==(Object other) => other is NoSession;

  @override
  int get hashCode => (NoSession).hashCode;
}

/// A launch waiting for its process (Steam client starting); always veiled.
final class PendingLaunch extends LifecycleSnapshot {
  const PendingLaunch({required this.applicationId, required this.title});

  @override
  final String applicationId;
  @override
  final String title;

  @override
  bool get launching => true;

  @override
  bool operator ==(Object other) =>
      other is PendingLaunch &&
      applicationId == other.applicationId &&
      title == other.title;

  @override
  int get hashCode => Object.hash(applicationId, title);
}

/// A followed process. [state] may be terminal while the session is torn down.
final class FollowedSession extends LifecycleSnapshot {
  const FollowedSession({
    required this.state,
    required this.applicationId,
    required this.title,
    this.guideState = GuideSessionState.closed,
    this.launching = false,
    this.applicationInFront = false,
  });

  final LifecycleState state;
  @override
  final String applicationId;
  @override
  final String title;
  final GuideSessionState guideState;
  @override
  final bool launching;
  @override
  final bool applicationInFront;

  @override
  bool get applicationOnScreen =>
      state == LifecycleState.running && guideState == GuideSessionState.closed;

  @override
  bool operator ==(Object other) =>
      other is FollowedSession &&
      state == other.state &&
      applicationId == other.applicationId &&
      title == other.title &&
      guideState == other.guideState &&
      launching == other.launching &&
      applicationInFront == other.applicationInFront;

  @override
  int get hashCode => Object.hash(
    state,
    applicationId,
    title,
    guideState,
    launching,
    applicationInFront,
  );
}
