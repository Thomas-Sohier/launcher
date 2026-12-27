// State of the "close the paused session before leaving?" prompt.
//
// Switching to desktop mode or restarting the launcher to finish an update
// ends the current session; when a game is kept paused, the prompt asks first
// so unsaved progress is not lost on an accidental press. Pure and
// synchronous: the prompt lives in the shared modal slot, the shell owns the
// input, and the caller runs the close-then-continue sequence.

import 'package:flutter/foundation.dart';

import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// Why the launcher is about to end the paused session.
enum SessionExitReason { desktopMode, updateRestart }

/// Rows of the prompt, in display order. Cancel comes first and is the
/// default: a double press of A must not throw a paused session away.
enum SessionExitChoice { cancel, closeAndContinue }

@immutable
final class SessionExitConfirmState implements LauncherModal {
  const SessionExitConfirmState({
    required this.runningTitle,
    required this.reason,
    this.selected = SessionExitChoice.cancel,
    this.back,
  });

  /// Display title of the paused software that would be closed.
  final String runningTitle;

  /// Action that requested ending the paused session.
  final SessionExitReason reason;

  final SessionExitChoice selected;

  /// Modal to return to on Cancel or B (the notes of an update); null closes
  /// the prompt.
  final LauncherModal? back;

  /// Moves the highlight, wrapping at both ends like the other modal lists.
  SessionExitConfirmState moved(int delta) => copyWith(
    selected: cycleChoice(SessionExitChoice.values, selected, delta),
  );

  SessionExitConfirmState copyWith({
    String? runningTitle,
    SessionExitReason? reason,
    SessionExitChoice? selected,
  }) => SessionExitConfirmState(
    runningTitle: runningTitle ?? this.runningTitle,
    reason: reason ?? this.reason,
    selected: selected ?? this.selected,
    back: back,
  );

  @override
  bool operator ==(Object other) =>
      other is SessionExitConfirmState &&
      other.runningTitle == runningTitle &&
      other.reason == reason &&
      other.selected == selected &&
      other.back == back;

  @override
  int get hashCode => Object.hash(runningTitle, reason, selected, back);
}
