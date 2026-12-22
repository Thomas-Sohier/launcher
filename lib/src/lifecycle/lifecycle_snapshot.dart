import 'package:flutter/foundation.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';

/// State of the launcher interface around an active application.
enum GuideSessionState { closed, acquiring, open, retained, returning, error }

/// Read-only lifecycle view consumed by UI observers.
@immutable
class LifecycleSnapshot {
  const LifecycleSnapshot({
    required this.state,
    required this.applicationId,
    required this.title,
    this.guideState = GuideSessionState.closed,
    this.inputIsolationState = InputIsolationState.released,
    this.inputIsolationGeneration = 0,
    this.launching = false,
    this.applicationInFront = false,
  });

  final LifecycleState state;
  final String applicationId;
  final String title;
  final GuideSessionState guideState;
  final InputIsolationState inputIsolationState;
  final int inputIsolationGeneration;

  /// The launch veil is up: from the A press (a Steam game may take minutes
  /// to start, with no process to follow yet) until the player comes back to
  /// the launcher (Guide, quick menu, exit, failure). Once the game draws it
  /// hides the launcher, so the veil only shows while the game is not on
  /// screen yet.
  final bool launching;

  /// The compositor shows the application, running or frozen, and not the
  /// launcher. A menu may be drawn above it.
  final bool applicationInFront;

  /// The application owns the screen: nothing of the launcher is visible,
  /// except a quick menu opened above it.
  bool get applicationOnScreen =>
      state == LifecycleState.running && guideState == GuideSessionState.closed;

  @override
  bool operator ==(Object other) =>
      other is LifecycleSnapshot &&
      state == other.state &&
      applicationId == other.applicationId &&
      title == other.title &&
      guideState == other.guideState &&
      inputIsolationState == other.inputIsolationState &&
      inputIsolationGeneration == other.inputIsolationGeneration &&
      launching == other.launching &&
      applicationInFront == other.applicationInFront;

  @override
  int get hashCode => Object.hash(
    launching,
    applicationInFront,
    state,
    applicationId,
    title,
    guideState,
    inputIsolationState,
    inputIsolationGeneration,
  );
}
