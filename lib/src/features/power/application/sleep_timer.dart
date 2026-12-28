// Sleep timer countdown: warns one minute before expiry, then suspends via
// [PowerPort.execute(PowerAction.sleep)] and resets to [SleepTimerOff].

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/power/application/power_port.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/power/models/sleep_timer_state.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/power_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// Clock used by [SleepTimerNotifier]; swapped in tests with `fake_async`.
final sleepTimerClockProvider = Provider<DateTime Function()>(
  (_) => DateTime.now,
);

/// Callback fired once, one minute before the sleep timer expires.
final sleepTimerWarningProvider = Provider<void Function()>(
  (ref) => () {
    final strings = ref.read(stringsProvider);
    ref
        .read(toastProvider.notifier)
        .show(strings.text('Going to sleep in 1 minute'));
  },
);

class SleepTimerNotifier extends Notifier<SleepTimerState> {
  static const warningLead = Duration(minutes: 1);
  static const tickInterval = Duration(seconds: 1);

  Timer? _timer;
  DateTime? _endsAt;
  Duration? _total;
  bool _warned = false;

  @override
  SleepTimerState build() {
    ref.onDispose(_stopTimer);
    return const SleepTimerOff();
  }

  /// Starts (or replaces) the sleep timer for [duration].
  /// Passing zero or a negative duration cancels the timer.
  void start(Duration duration) {
    _stopTimer();
    if (duration <= Duration.zero) {
      _endsAt = null;
      _total = null;
      _warned = false;
      state = const SleepTimerOff();
      return;
    }
    final now = ref.read(sleepTimerClockProvider)();
    final endsAt = now.add(duration);
    _endsAt = endsAt;
    _total = duration;
    _warned = false;
    state = SleepTimerActive(
      endsAt: endsAt,
      total: duration,
      remaining: duration,
    );
    _timer = Timer.periodic(tickInterval, (_) => _onTick());
  }

  /// Convenience wrapper for preset durations in minutes (`0` cancels).
  void setMinutes(int minutes) =>
      minutes <= 0 ? cancel() : start(Duration(minutes: minutes));

  /// Cancels any running countdown and resets to [SleepTimerOff].
  void cancel() {
    _stopTimer();
    _endsAt = null;
    _total = null;
    _warned = false;
    state = const SleepTimerOff();
  }

  void _onTick() {
    final endsAt = _endsAt;
    final total = _total;
    if (endsAt == null || total == null) {
      cancel();
      return;
    }
    final remaining = endsAt.difference(ref.read(sleepTimerClockProvider)());
    if (remaining <= Duration.zero) {
      cancel();
      unawaited(_suspend());
      return;
    }
    if (!_warned && total > warningLead && remaining <= warningLead) {
      _warned = true;
      ref.read(sleepTimerWarningProvider)();
    }
    state = SleepTimerActive(
      endsAt: endsAt,
      total: total,
      remaining: remaining,
    );
  }

  Future<void> _suspend() async {
    try {
      await ref.read(powerPortProvider).execute(PowerAction.sleep);
    } on PowerExecutionException catch (e) {
      Log.app.warning('sleep timer failed to suspend', e);
      if (ref.mounted) {
        final strings = ref.read(stringsProvider);
        ref
            .read(toastProvider.notifier)
            .error(
              strings.labelled('Could not run the power action', e.message),
            );
      }
    } on Object catch (e) {
      Log.app.warning('sleep timer failed to suspend', e);
      if (ref.mounted) {
        final strings = ref.read(stringsProvider);
        ref
            .read(toastProvider.notifier)
            .error(strings.labelled('Could not run the power action', e));
      }
    }
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }
}
