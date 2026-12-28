import 'package:dbus/dbus.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:test/test.dart';

class _FakeBus implements DBusClient {
  int closedCount = 0;

  @override
  Future<void> close() async {
    closedCount++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('DBusHub', () {
    test('never opens sockets in its constructor', () async {
      var systemOpens = 0;
      var sessionOpens = 0;
      final hub = DBusHub(
        systemFactory: () {
          systemOpens++;
          return _FakeBus();
        },
        sessionFactory: () {
          sessionOpens++;
          return _FakeBus();
        },
      );
      expect(systemOpens, 0);
      expect(sessionOpens, 0);
      await hub.close();
      expect(systemOpens, 0);
      expect(sessionOpens, 0);
    });

    test('shares opened clients and closes only opened ones', () async {
      var systemOpens = 0;
      final fakeSystem = _FakeBus();
      final hub = DBusHub(
        systemFactory: () {
          systemOpens++;
          return fakeSystem;
        },
        sessionFactory: () => fail('session bus should not be opened'),
      );

      expect(hub.system, same(fakeSystem));
      expect(hub.system, same(fakeSystem));
      expect(systemOpens, 1);

      await hub.close();
      expect(fakeSystem.closedCount, 1);
    });

    test('returns null and false cleanly when bus fails to open', () async {
      var opens = 0;
      final hub = DBusHub(
        systemFactory: () {
          opens++;
          throw StateError('no system bus');
        },
        sessionFactory: () => throw StateError('no session bus'),
      );

      expect(hub.system, isNull);
      expect(hub.system, isNull);
      expect(opens, 1);
      expect(await hub.hasService('org.freedesktop.NetworkManager'), isFalse);
      expect(
        await hub.hasService('org.freedesktop.ScreenSaver', session: true),
        isFalse,
      );

      // Closing clears failure cache so a subsequent reconnect can succeed.
      await hub.close();
    });

    test('hasService queries the selected bus and catches errors', () async {
      final sysBus = _FakeBus();
      final sesBus = _FakeBus();
      final queried = <(DBusClient, String)>[];
      final hub = DBusHub(
        systemFactory: () => sysBus,
        sessionFactory: () => sesBus,
        serviceCheck: (client, name) async {
          queried.add((client, name));
          if (name == 'boom') throw StateError('timeout');
          return name == 'org.freedesktop.NetworkManager';
        },
      );

      expect(await hub.hasService('org.freedesktop.NetworkManager'), isTrue);
      expect(
        await hub.hasService('org.freedesktop.ScreenSaver', session: true),
        isFalse,
      );
      expect(await hub.hasService('boom'), isFalse);
      expect(queried, [
        (sysBus, 'org.freedesktop.NetworkManager'),
        (sesBus, 'org.freedesktop.ScreenSaver'),
        (sysBus, 'boom'),
      ]);
      await hub.close();
    });
  });
}
