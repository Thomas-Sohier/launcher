import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/shared/async/state_watch.dart';

/// A state read by [watchState], with a fake event source.
class _Source {
  _Source() {
    addTearDown(closeSinks);
  }

  /// Closes what this fake created.
  void closeSinks() => unawaited(changes.close());

  int value = 0;
  int reads = 0;
  final changes = StreamController<void>();

  Future<int> read() async {
    reads++;
    return value;
  }

  Stream<int> watch({Duration? poll}) => watchState(
    read: read,
    changes: changes.stream,
    pollEvery: (_) => poll,
    fallback: const Duration(seconds: 5),
  );
}

void main() {
  test('reads once, then again after each burst of events', () {
    fakeAsync((async) {
      final source = _Source();
      final values = <int>[];
      source.watch().listen(values.add);
      async.flushMicrotasks();
      expect(values, [0]);

      source.value = 1;
      source.changes
        ..add(null)
        ..add(null)
        ..add(null);
      async.elapse(const Duration(milliseconds: 100));
      source.changes.add(null);
      async.elapse(const Duration(milliseconds: 300));
      expect(values, [0, 1]);
      expect(source.reads, 2, reason: 'one burst, one reading');

      // An event without change emits nothing.
      source.changes.add(null);
      async.elapse(const Duration(seconds: 1));
      expect(values, [0, 1]);
      expect(source.reads, 3);

      // Nothing moves without events: no polling.
      async.elapse(const Duration(minutes: 5));
      expect(source.reads, 3);
    });
  });

  test('polls only while the last value asks for it', () {
    fakeAsync((async) {
      final source = _Source();
      final values = <int>[];
      watchState(
        read: source.read,
        changes: source.changes.stream,
        pollEvery: (value) => value > 0 ? const Duration(seconds: 30) : null,
        fallback: const Duration(seconds: 5),
      ).listen(values.add);
      async.elapse(const Duration(minutes: 2));
      expect(source.reads, 1);

      source.value = 1;
      source.changes.add(null);
      async.elapse(const Duration(seconds: 1));
      expect(values, [0, 1]);
      source.value = 2;
      async.elapse(const Duration(seconds: 30));
      expect(values, [0, 1, 2]);
      expect(source.reads, 3);

      source.value = 0;
      async.elapse(const Duration(seconds: 30));
      async.elapse(const Duration(minutes: 2));
      expect(values, [0, 1, 2, 0]);
      expect(source.reads, 4);
    });
  });

  test('falls back on polling when the events fail', () {
    fakeAsync((async) {
      final source = _Source();
      final values = <int>[];
      source.watch().listen(values.add);
      async.flushMicrotasks();
      source.changes.addError(StateError('no netlink'));
      async.flushMicrotasks();
      expect(source.changes.hasListener, isFalse);

      source.value = 7;
      async.elapse(const Duration(seconds: 5));
      expect(values, [0, 7]);
      async.elapse(const Duration(seconds: 50));
      expect(source.reads, 12);
    });
  });

  test('cancelling stops the events and the timers', () {
    fakeAsync((async) {
      final source = _Source();
      final subscription = source
          .watch(poll: const Duration(seconds: 1))
          .listen((_) {});
      async.flushMicrotasks();
      expect(source.changes.hasListener, isTrue);
      subscription.cancel();
      async.flushMicrotasks();
      expect(source.changes.hasListener, isFalse);
      async.elapse(const Duration(minutes: 1));
      expect(source.reads, 1);
    });
  });

  test('custom equality drops equal values', () {
    fakeAsync((async) {
      var list = [1];
      final values = <List<int>>[];
      final changes = StreamController<void>();
      addTearDown(changes.close);
      watchState(
        read: () async => list,
        changes: changes.stream,
        pollEvery: (_) => null,
        fallback: const Duration(seconds: 5),
        equals: listEquals<int>,
      ).listen(values.add);
      async.flushMicrotasks();
      list = [1];
      changes.add(null);
      async.elapse(const Duration(seconds: 1));
      expect(values, [
        [1],
      ]);
    });
  });
}
