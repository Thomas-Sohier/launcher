import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/key_repeater.dart';

void main() {
  late List<NavKey> fired;
  Object? surface = 'home';

  KeyRepeater make() => KeyRepeater(
    onRepeat: fired.add,
    surface: () => surface,
    interval: const Duration(milliseconds: 100),
  );

  setUp(() {
    fired = [];
    surface = 'home';
  });

  const ms = Duration(milliseconds: 1);

  test('a held direction waits, then repeats at the interval', () {
    fakeAsync((async) {
      final r = make()..handle(const NavEvent(NavKey.right, pressed: true));
      async.elapse(ms * 399);
      expect(fired, isEmpty);
      async.elapse(ms * 1);
      expect(fired, [NavKey.right]);
      async.elapse(ms * 300);
      expect(fired, List.filled(4, NavKey.right));
      r.cancel();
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
}
