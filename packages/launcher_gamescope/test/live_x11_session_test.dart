// Contre un vrai serveur X, donc à la demande :
//   X11_TEST_DISPLAY=:7 dart test test/live_x11_session_test.dart
// (voir docs/monorepo.md pour en lancer un sans écran).

import 'dart:io';

import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:test/test.dart';

void main() {
  final display = Platform.environment['X11_TEST_DISPLAY'];
  const property = 'SWITCH_LAUNCHER_TEST';

  group('LinuxX11Session', () {
    test('writes, reads and observes a root property', () async {
      final session = await LinuxX11Session.open(display: display);
      addTearDown(session.close);
      final changed = session.events.firstWhere((e) => e.property == property);

      await session.writeCardinals(session.rootWindow, property, [7, 42]);

      expect(
        await session.readCardinals(session.rootWindow, property),
        [7, 42],
      );
      final event = await changed.timeout(const Duration(seconds: 2));
      expect(event.kind, X11EventKind.propertyChanged);
      expect(event.window, session.rootWindow);
      expect(await session.listWindows(), isA<List<X11Window>>());
    });

    test('a vanished window is an absent value, not a crash', () async {
      final session =
          await LinuxX11Session.open(display: display, watchEvents: false);
      addTearDown(session.close);
      await expectLater(
        session.readCardinals(0x1ffffff, property),
        throwsA(isA<X11Exception>()),
      );
    });

    test('closing while events flow, twice, then using it', () async {
      final session = await LinuxX11Session.open(display: display);
      final other =
          await LinuxX11Session.open(display: display, watchEvents: false);
      addTearDown(other.close);
      for (var i = 0; i < 50; i++) {
        await other.writeCardinals(other.rootWindow, property, [i]);
      }
      final done = session.events.drain<void>();
      await session.close();
      await session.close();
      await done;
      await expectLater(session.listWindows(), throwsA(isA<X11Exception>()));
      // Laisse arriver les derniers messages de l'isolate.
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });

    test('a missing server is a typed error', () {
      expect(
        LinuxX11Session.open(display: ':9999'),
        throwsA(isA<X11Exception>()),
      );
    });
  }, skip: display == null ? 'X11_TEST_DISPLAY non défini' : false);
}
