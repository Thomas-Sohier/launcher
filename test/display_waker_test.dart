import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/lifecycle/display_waker.dart';

import 'support/lifecycle_fakes.dart';

class _Compositor extends NoopCompositor {
  int wakes = 0;
  bool fail = false;
  Completer<void>? gate;

  @override
  Future<void> wakeDisplay() async {
    wakes++;
    if (fail) throw StateError('no display');
    await gate?.future;
  }
}

void main() {
  late _Compositor compositor;
  late DateTime now;
  late DisplayWaker waker;

  setUp(() {
    compositor = _Compositor();
    now = DateTime(2026);
    waker = DisplayWaker(compositor, clock: () => now);
  });

  test('wakes at most once per interval', () async {
    await waker.wake();
    now = now.add(const Duration(seconds: 4));
    await waker.wake();
    expect(compositor.wakes, 1);
    now = now.add(const Duration(seconds: 1));
    await waker.wake();
    expect(compositor.wakes, 2);
  });

  test('a failure is swallowed and still counts for the interval', () async {
    compositor.fail = true;
    await waker.wake();
    await waker.wake();
    expect(compositor.wakes, 1);
  });

  test('a wake still in flight is not repeated', () async {
    compositor.gate = Completer<void>();
    final first = waker.wake();
    await waker.wake();
    expect(compositor.wakes, 1);
    compositor.gate!.complete();
    await first;
  });
}
