// Failures the lifecycle tells the player about. The technical detail stays in
// the log; the UI words each kind (`AppStrings.lifecycleError`).

import 'package:flutter/foundation.dart';

enum LifecycleErrorKind {
  launchFailed,
  noWindow,
  steamElsewhere,
  steamNotStarted,
  alreadyRunning,
  guideUnavailable,
  quickMenuUnavailable,
  quickMenuStuck,
  retainFailed,
  returnFailed,
  pauseFailed,
  closeFailed,
  appStopped,
  followFailed,
  displayFailed,
  cleanupFailed,
  inputStuck,
  homeUnavailable,
  pausedSessionLost,

  /// Good news: an application frozen by a crash runs again.
  pausedSessionResumed,
}

@immutable
class LifecycleError {
  const LifecycleError(this.kind, {this.title = ''});

  final LifecycleErrorKind kind;

  /// Title of the application concerned, empty when there is none.
  final String title;

  bool get isFailure => kind != LifecycleErrorKind.pausedSessionResumed;

  @override
  bool operator ==(Object other) =>
      other is LifecycleError && other.kind == kind && other.title == title;

  @override
  int get hashCode => Object.hash(kind, title);

  @override
  String toString() => 'LifecycleError(${kind.name}, $title)';
}
