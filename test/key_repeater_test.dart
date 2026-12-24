import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/key_repeater.dart';

void main() {
  late List<NavKey> fired;
  Object? surface = 'home';

  KeyRepeater make({
    Duration initialDelay = const Duration(milliseconds: 380),
    Duration interval = const Duration(milliseconds: 110),
    Duration fastInterval = const Duration(milliseconds: 65),
    int accelerateAfter = 8,
  }) => KeyRepeater(
    onRepeat: fired.add,
    surface: () => surface,
    initialDelay: initialDelay,
    interval: interval,
    fastInterval: fastInterval,
    accelerateAfter: accelerateAfter,
  );

  setUp(() {
    fired = [];
    surface = 'home';
  });

  const ms = Duration(milliseconds: 1);

  test('a held direction waits, then repeats at the configured interval', () {
    fakeAsync((async) {
      final r = make(
        initialDelay: const Duration(milliseconds: 400),
        interval: const Duration(milliseconds: 100),
        fastInterval: const Duration(milliseconds: 100),
      )..handle(const NavEvent(NavKey.right, pressed: true));
      async.elapse(ms * 399);
      expect(fired, isEmpty);
      async.elapse(ms * 1);
      expect(fired, [NavKey.right]);
      async.elapse(ms * 300);
      expect(fired, List.filled(4, NavKey.right));
      r.cancel();
    });
  });

  test('default repeat accelerates progressively from 110ms down to 65ms', () {
    fakeAsync((async) {
      final timestamps = <int>[];
      var elapsed = 0;
      final r = KeyRepeater(
        onRepeat: (_) => timestamps.add(elapsed),
        surface: () => surface,
      )..handle(const NavEvent(NavKey.right, pressed: true));

      for (var i = 0; i < 2000; i++) {
        elapsed += 1;
        async.elapse(ms);
      }
      r.cancel();

      // First repeat fires after initialDelay (380ms).
      expect(timestamps.first, 380);
      // Interval starts at 110ms and shrinks smoothly to 65ms.
      final gaps = [
        for (var i = 1; i < timestamps.length; i++)
          timestamps[i] - timestamps[i - 1],
      ];
      expect(gaps.first, 110);
      expect(gaps.last, 65);
      // Monotonically non-increasing (smooth acceleration).
      for (var i = 1; i < gaps.length; i++) {
        expect(gaps[i], lessThanOrEqualTo(gaps[i - 1]));
      }
    });
  });

  test('releasing resets acceleration back to initial interval', () {
    fakeAsync((async) {
      final timestamps = <int>[];
      var elapsed = 0;
      final r = KeyRepeater(
        onRepeat: (_) => timestamps.add(elapsed),
        surface: () => surface,
      )..handle(const NavEvent(NavKey.right, pressed: true));

      for (var i = 0; i < 1200; i++) {
        elapsed += 1;
        async.elapse(ms);
      }
      expect(timestamps.last - timestamps[timestamps.length - 2], 65);

      r.handle(const NavEvent(NavKey.right, pressed: false));
      timestamps.clear();
      elapsed = 0;
      r.handle(const NavEvent(NavKey.right, pressed: true));
      for (var i = 0; i < 500; i++) {
        elapsed += 1;
        async.elapse(ms);
      }
      r.cancel();
      expect(timestamps, [380, 490]);
    });
  });

  test('release stops the repetition', () {
    fakeAsync((async) {
      final r = make()..handle(const NavEvent(NavKey.down, pressed: true));
      async.elapse(ms * 600);
      final before = fired.length;
      r.handle(const NavEvent(NavKey.down, pressed: false));
      async.elapse(ms * 2000);
      expect(fired.length, before);
      expect(r.held, isNull);
    });
  });

  test('a short tap never repeats', () {
    fakeAsync((async) {
      final r = make()..handle(const NavEvent(NavKey.up, pressed: true));
      async.elapse(ms * 200);
      r.handle(const NavEvent(NavKey.up, pressed: false));
      async.elapse(ms * 2000);
      expect(fired, isEmpty);
    });
  });

  test('action buttons never repeat', () {
    fakeAsync((async) {
      final r = make();
      for (final k in [NavKey.a, NavKey.b, NavKey.l, NavKey.r, NavKey.plus]) {
        r.handle(NavEvent(k, pressed: true));
        async.elapse(ms * 2000);
        r.handle(NavEvent(k, pressed: false));
      }
      expect(fired, isEmpty);
    });
  });

  test('another direction takes over; another key stops it', () {
    fakeAsync((async) {
      final r = make()..handle(const NavEvent(NavKey.left, pressed: true));
      async.elapse(ms * 500);
      r.handle(const NavEvent(NavKey.down, pressed: true));
      fired.clear();
      async.elapse(ms * 500);
      expect(fired.toSet(), {NavKey.down});
      r.handle(const NavEvent(NavKey.a, pressed: true));
      fired.clear();
      async.elapse(ms * 2000);
      expect(fired, isEmpty);
    });
  });

  test('stops when the surface changes or a game takes the foreground', () {
    fakeAsync((async) {
      final r = make()..handle(const NavEvent(NavKey.right, pressed: true));
      async.elapse(ms * 500);
      expect(fired, isNotEmpty);
      surface = 'modal';
      fired.clear();
      async.elapse(ms * 2000);
      expect(fired, isEmpty);
      expect(r.held, isNull);

      surface = null; // application in the foreground: no repetition at all
      r.handle(const NavEvent(NavKey.right, pressed: true));
      async.elapse(ms * 2000);
      expect(fired, isEmpty);
    });
  });

  test('custom volume repeater repeats held volume keys until release', () {
    fakeAsync((async) {
      final r = KeyRepeater(
        onRepeat: fired.add,
        surface: () => #volume,
        repeats: (key) => key == NavKey.volumeUp || key == NavKey.volumeDown,
        initialDelay: const Duration(milliseconds: 350),
        interval: const Duration(milliseconds: 100),
        fastInterval: const Duration(milliseconds: 100),
      )..handle(const NavEvent(NavKey.volumeDown, pressed: true));

      async.elapse(ms * 349);
      expect(fired, isEmpty);
      async.elapse(ms * 1);
      expect(fired, [NavKey.volumeDown]);
      async.elapse(ms * 200);
      expect(fired, [NavKey.volumeDown, NavKey.volumeDown, NavKey.volumeDown]);

      r.handle(const NavEvent(NavKey.volumeDown, pressed: false));
      async.elapse(ms * 500);
      expect(fired, hasLength(3));
      r.cancel();
    });
  });
}
