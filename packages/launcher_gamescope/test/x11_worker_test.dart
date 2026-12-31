import 'dart:collection';
import 'dart:io';

import 'package:launcher_gamescope/src/x11_session.dart';
import 'package:launcher_gamescope/src/x11_worker.dart';
import 'package:launcher_gamescope/src/x_connection.dart';
import 'package:launcher_linux_ffi/fd_wait.dart';
import 'package:test/test.dart';

const int _fakeRoot = 0x42;

class _FakeEvent {
  const _FakeEvent(this.type, this.window, this.atom);
  final int type;
  final int window;
  final int atom;
}

class _FakeX11Connection implements X11WorkerConnection {
  _FakeX11Connection({this.keyInjectionSupported = true})
      : _fdSignal = WakeSignal();

  final WakeSignal _fdSignal;
  final bool keyInjectionSupported;
  bool _fdClosed = false;

  final Map<int, Map<String, List<int>>> _properties = {
    10: {
      '_NET_WM_PID': [1001],
    },
    // Fenêtre 20 : lecture de _NET_WM_PID échoue (fenêtre disparue).
    // Fenêtre 30 : pas de _NET_WM_PID.
  };
  final List<int> _children = [10, 20, 30];
  final Map<int, String> _atoms = {
    1: 'STEAM_GAME',
    2: 'GAMESCOPECTRL_BASELAYER_APPID',
  };
  final Queue<_FakeEvent> _events = Queue();

  int selectEventsCalls = 0;
  int drainEventsCalls = 0;
  final List<int> sentKeysyms = [];

  @override
  int get root => _fakeRoot;

  @override
  int get fd => _fdSignal.fd;

  @override
  bool get supportsKeyInjection => keyInjectionSupported;

  @override
  List<int> children() => List.of(_children);

  @override
  int? clientPid(int window) => null;

  @override
  List<int>? readCardinals(int window, String property) {
    if (property == 'STATS') {
      return [selectEventsCalls, drainEventsCalls];
    }
    if (property == 'SENT_KEYSYMS') {
      return List.of(sentKeysyms);
    }
    if (property == 'FAIL') {
      throw const X11Exception('BadWindow');
    }
    if (property == 'SLOW') {
      sleep(const Duration(milliseconds: 250));
      return [99];
    }
    if (property == 'CRASH') {
      throw StateError('fatal worker crash');
    }
    if (property == 'KILL_FD') {
      _closeFd();
      return null;
    }
    if (window == 20 && property == '_NET_WM_PID') {
      throw const X11Exception('window vanished');
    }
    return _properties[window]?[property];
  }

  @override
  void writeCardinals(int window, String property, List<int> values) {
    if (property == 'SLOW_WRITE') {
      sleep(const Duration(milliseconds: 250));
    }
    if (property == 'EMIT_ON_WRITE') {
      _events.add(const _FakeEvent(createNotify, 50, 0));
      _events.add(_FakeEvent(propertyNotify, window, 1));
      _events.add(const _FakeEvent(destroyNotify, 50, 0));
    }
    if (property == 'KILL_FD') {
      _closeFd();
      return;
    }
    (_properties[window] ??= {})[property] = List.of(values);
  }

  @override
  void sendKeysym(int keysym) {
    if (keysym == 0xdead) {
      throw const X11Exception('XTest unavailable');
    }
    sentKeysyms.add(keysym);
  }

  @override
  void selectEvents(int window, int mask) {
    selectEventsCalls++;
  }

  @override
  String? atomName(int atom) => _atoms[atom];

  @override
  void drainEvents(void Function(int type, int window, int atom) onEvent) {
    drainEventsCalls++;
    while (_events.isNotEmpty) {
      final event = _events.removeFirst();
      onEvent(event.type, event.window, event.atom);
    }
    if (!_fdClosed) {
      _fdSignal.clear();
    }
  }

  void _closeFd() {
    if (_fdClosed) return;
    _fdClosed = true;
    _fdSignal.close();
  }

  @override
  void close() {
    _closeFd();
  }
}

X11WorkerConnection _openFake(String? display) => _FakeX11Connection();

X11WorkerConnection _openNoXTest(String? display) =>
    _FakeX11Connection(keyInjectionSupported: false);

X11WorkerConnection _openFailing(String? display) {
  throw X11Exception('cannot open ${display ?? r'$DISPLAY'}');
}

void main() {
  group('X11Worker', () {
    test('returns rootWindow, reads/writes properties and lists windows',
        () async {
      final worker = await X11Worker.start(
        ':fake',
        openConnection: _openFake,
      );
      addTearDown(worker.close);

      expect(worker.rootWindow, _fakeRoot);
      expect(await worker.readCardinals(_fakeRoot, 'MISSING'), isNull);

      await worker.writeCardinals(_fakeRoot, 'PROP', [7, 42]);
      expect(await worker.readCardinals(_fakeRoot, 'PROP'), [7, 42]);

      final windows = await worker.listWindows();
      expect(
        [for (final w in windows) (w.id, w.pid)],
        [(10, 1001), (20, null), (30, null)],
      );
    });

    test('handles concurrent requests without mixing replies', () async {
      final worker = await X11Worker.start(
        ':fake',
        openConnection: _openFake,
      );
      addTearDown(worker.close);

      final writes = <Future<void>>[];
      for (var i = 0; i < 20; i++) {
        writes.add(worker.writeCardinals(100 + i, 'VAL', [i, i * 2]));
      }
      await Future.wait(writes);

      final reads = await Future.wait([
        for (var i = 0; i < 20; i++) worker.readCardinals(100 + i, 'VAL'),
      ]);
      for (var i = 0; i < 20; i++) {
        expect(reads[i], [i, i * 2]);
      }
    });

    test('propagates X11Exception per request and keeps worker alive',
        () async {
      final worker = await X11Worker.start(
        ':fake',
        openConnection: _openFake,
      );
      addTearDown(worker.close);

      await expectLater(
        worker.readCardinals(_fakeRoot, 'FAIL'),
        throwsA(
          isA<X11Exception>().having((e) => e.message, 'message', 'BadWindow'),
        ),
      );
      expect(await worker.readCardinals(10, '_NET_WM_PID'), [1001]);
    });

    test('times out slow requests and ignores late replies', () async {
      final worker = await X11Worker.start(
        ':fake',
        requestTimeout: const Duration(milliseconds: 50),
        openConnection: _openFake,
      );
      addTearDown(worker.close);

      await expectLater(
        worker.readCardinals(_fakeRoot, 'SLOW'),
        throwsA(
          isA<X11Exception>()
              .having((e) => e.message, 'message', 'X11 request timed out'),
        ),
      );

      // Une fois la requête lente terminée dans le worker, la réponse tardive
      // est ignorée et le worker reste utilisable.
      await Future<void>.delayed(const Duration(milliseconds: 260));
      expect(await worker.readCardinals(10, '_NET_WM_PID'), [1001]);
    });

    test('fails in-flight and future requests when worker crashes', () async {
      final worker = await X11Worker.start(
        ':fake',
        openConnection: _openFake,
      );

      final crash = worker.readCardinals(_fakeRoot, 'CRASH');
      final trailing = worker.readCardinals(10, '_NET_WM_PID');

      await expectLater(crash, throwsA(isA<X11Exception>()));
      await expectLater(trailing, throwsA(isA<X11Exception>()));

      await expectLater(
        worker.listWindows(),
        throwsA(
          isA<X11Exception>().having(
            (e) => e.message,
            'message',
            'X11 connection is closed',
          ),
        ),
      );
      await worker.close();
    });

    test('exits cleanly when connection fd fails in poll()', () async {
      final worker = await X11Worker.start(
        ':fake',
        openConnection: _openFake,
      );

      // Ferme le fd côté fausse connexion : poll() renvoie POLLNVAL.
      await worker.writeCardinals(_fakeRoot, 'KILL_FD', [1]);
      await Future<void>.delayed(const Duration(milliseconds: 100));

      await expectLater(
        worker.listWindows(),
        throwsA(
          isA<X11Exception>().having(
            (e) => e.message,
            'message',
            'X11 connection is closed',
          ),
        ),
      );
      await worker.close();
    });

    test('forwards events produced during a synchronous request', () async {
      final worker = await X11Worker.start(
        ':fake',
        openConnection: _openFake,
      );
      addTearDown(worker.close);

      final received = <X11Event>[];
      final sub = worker.events.listen(received.add);
      addTearDown(sub.cancel);

      await worker.writeCardinals(_fakeRoot, 'EMIT_ON_WRITE', [1]);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(received, hasLength(3));
      expect(received[0].kind, X11EventKind.windowCreated);
      expect(received[0].window, 50);
      expect(received[1].kind, X11EventKind.propertyChanged);
      expect(received[1].window, _fakeRoot);
      expect(received[1].property, 'STEAM_GAME');
      expect(received[2].kind, X11EventKind.windowDestroyed);
      expect(received[2].window, 50);
    });

    test('watchEvents: false skips selectEvents and drainEvents', () async {
      final worker = await X11Worker.start(
        ':fake',
        watchEvents: false,
        openConnection: _openFake,
      );
      addTearDown(worker.close);

      await worker.writeCardinals(_fakeRoot, 'EMIT_ON_WRITE', [1]);
      expect(await worker.readCardinals(_fakeRoot, 'STATS'), [0, 0]);
    });

    test('close() is idempotent, fails pending requests and rejects new ones',
        () async {
      final worker = await X11Worker.start(
        ':fake',
        openConnection: _openFake,
      );

      final inFlight = worker.writeCardinals(_fakeRoot, 'SLOW_WRITE', [1]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final closeFuture = worker.close();
      final closeAgain = worker.close();

      await expectLater(
        inFlight,
        throwsA(
          isA<X11Exception>().having(
            (e) => e.message,
            'message',
            'X11 connection is closed',
          ),
        ),
      );
      await closeFuture;
      await closeAgain;

      await expectLater(
        worker.readCardinals(_fakeRoot, 'PROP'),
        throwsA(
          isA<X11Exception>().having(
            (e) => e.message,
            'message',
            'X11 connection is closed',
          ),
        ),
      );
    });

    test('supportsKeyInjection returns connection capability', () async {
      final supported = await X11Worker.start(
        ':fake',
        openConnection: _openFake,
      );
      addTearDown(supported.close);
      expect(await supported.supportsKeyInjection(), isTrue);

      final unsupported = await X11Worker.start(
        ':fake',
        openConnection: _openNoXTest,
      );
      addTearDown(unsupported.close);
      expect(await unsupported.supportsKeyInjection(), isFalse);
    });

    test('sendKeysym forwards keysyms and surfaces X11Exception', () async {
      final worker = await X11Worker.start(
        ':fake',
        openConnection: _openFake,
      );
      addTearDown(worker.close);

      await worker.sendKeysym(0x0061);
      await worker.sendKeysym(0xff0d);
      expect(
        await worker.readCardinals(_fakeRoot, 'SENT_KEYSYMS'),
        [0x0061, 0xff0d],
      );

      await expectLater(
        worker.sendKeysym(0xdead),
        throwsA(
          isA<X11Exception>()
              .having((e) => e.message, 'message', 'XTest unavailable'),
        ),
      );
    });

    test('start() surfaces opener X11Exception cleanly', () async {
      await expectLater(
        X11Worker.start(':missing', openConnection: _openFailing),
        throwsA(
          isA<X11Exception>()
              .having((e) => e.message, 'message', 'cannot open :missing'),
        ),
      );
    });
  }, skip: Platform.isLinux ? false : 'Requires Linux');
}
