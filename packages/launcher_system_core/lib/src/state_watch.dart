// A system state followed by events, polled only where events fall short.
//
// The platform backends of the status bar read a state on demand (files,
// APIs) and are told *that* something changed, not what: this reads once,
// again after each burst of [changes], and on a slow timer only while the
// last value needs it (Wi-Fi signal, battery percentage).

import 'dart:async';

import 'package:logging/logging.dart';

final _defaultLog = Logger('launcher_system_core.state_watch');

/// Reads [read] when listened to, then [settle] after each burst of
/// [changes], and [pollEvery] after the last read when it returns a delay.
/// Emits only values that differ ([equals], `==` by default).
///
/// If [changes] fails or ends, events are given up on and [read] runs every
/// [fallback] instead (never again when it is null). [read] must not throw.
Stream<T> watchState<T>({
  required Future<T> Function() read,
  required Stream<void> changes,
  required Duration? Function(T current) pollEvery,
  required Duration? fallback,
  Duration settle = const Duration(milliseconds: 250),
  bool Function(T previous, T next)? equals,
  String name = 'watchState',
  Logger? logger,
}) {
  final log = logger ?? _defaultLog;
  late final StreamController<T> controller;
  StreamSubscription<void>? subscription;
  Timer? settleTimer;
  Timer? pollTimer;
  var closed = false;
  var reading = false;
  var dirty = false;
  var eventsLost = false;
  (T,)? last;
  late final Future<void> Function() refresh;

  void schedulePoll() {
    pollTimer?.cancel();
    final current = last;
    final every = eventsLost
        ? fallback
        : current == null
        ? null
        : pollEvery(current.$1);
    pollTimer = every == null ? null : Timer(every, refresh);
  }

  refresh = () async {
    if (closed) return;
    if (reading) {
      dirty = true;
      return;
    }
    reading = true;
    try {
      do {
        dirty = false;
        final next = await read();
        if (closed) return;
        final previous = last;
        final same =
            previous != null &&
            (equals?.call(previous.$1, next) ?? previous.$1 == next);
        if (!same) {
          last = (next,);
          log.fine('$name: $next');
          controller.add(next);
        }
      } while (dirty);
    } finally {
      reading = false;
    }
    schedulePoll();
  };

  void giveUpEvents(Object? error) {
    if (eventsLost) return;
    eventsLost = true;
    log.warning(
      '$name: no change events (${error ?? 'stream ended'}): '
      '${fallback == null ? 'not followed' : 'polling every ${fallback.inSeconds} s'}',
    );
    settleTimer?.cancel();
    if (!reading) schedulePoll();
  }

  controller = StreamController<T>(
    onListen: () {
      subscription = changes.listen(
        (_) {
          settleTimer?.cancel();
          settleTimer = Timer(settle, refresh);
        },
        onError: (Object error) {
          giveUpEvents(error);
          subscription?.cancel();
        },
        onDone: () => giveUpEvents(null),
      );
      refresh();
    },
    onCancel: () async {
      closed = true;
      settleTimer?.cancel();
      pollTimer?.cancel();
      await subscription?.cancel();
      // Single subscription: nobody can listen again.
      unawaited(controller.close());
    },
  );
  return controller.stream;
}
