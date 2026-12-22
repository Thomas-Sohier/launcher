// Current time, injectable: the status bar clock reads it through this
// provider so tests and captures render a fixed instant.

import 'package:flutter_riverpod/flutter_riverpod.dart';

final clockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// Time elapsed on the monotonic clock, to measure durations: on Linux it
/// stands still while the machine sleeps.
final monotonicClockProvider = Provider<Duration Function()>((_) {
  final clock = Stopwatch()..start();
  return () => clock.elapsed;
});
