import 'package:flutter/foundation.dart';

/// Preset countdown lengths in minutes; `0` turns the sleep timer off.
const List<int> sleepTimerMinutesChoices = [0, 15, 30, 45, 60, 90];

/// Current state of the sleep timer countdown.
@immutable
sealed class SleepTimerState {
  const SleepTimerState();

  const factory SleepTimerState.off() = SleepTimerOff;

  const factory SleepTimerState.active({
    required DateTime endsAt,
    required Duration total,
    required Duration remaining,
  }) = SleepTimerActive;
}

final class SleepTimerOff extends SleepTimerState {
  const SleepTimerOff();

  @override
  bool operator ==(Object other) => other is SleepTimerOff;

  @override
  int get hashCode => (SleepTimerOff).hashCode;

  @override
  String toString() => 'SleepTimerOff()';
}

final class SleepTimerActive extends SleepTimerState {
  const SleepTimerActive({
    required this.endsAt,
    required this.total,
    required this.remaining,
  });

  final DateTime endsAt;
  final Duration total;
  final Duration remaining;

  @override
  bool operator ==(Object other) =>
      other is SleepTimerActive &&
      other.endsAt == endsAt &&
      other.total == total &&
      other.remaining == remaining;

  @override
  int get hashCode => Object.hash(endsAt, total, remaining);

  @override
  String toString() =>
      'SleepTimerActive(endsAt: $endsAt, total: $total, remaining: $remaining)';
}
