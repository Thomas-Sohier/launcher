import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/gamescope/gamescope_app_ids.dart';
import 'package:switch_launcher/src/gamescope/gamescope_compositor.dart';
import 'package:switch_launcher/src/gamescope/gamescope_connector.dart';
import 'package:switch_launcher/src/gamescope/gamescope_session.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/sway/sway_connector.dart';

const _root = 1;
const _launcherPid = 100;

/// Session X11 factice : propriétés en mémoire, aucun serveur ni libX11.
class _FakeX11 implements X11Session {
  _FakeX11([this.root = _root]) {
    addTearDown(closeSinks);
  }

  /// Closes what this fake created.
  Future<void> closeSinks() => controller.close();

  final int root;

  final Map<(int, String), List<int>> properties = {};
  final List<X11Window> windows = [];
  final List<(int, String, List<int>)> writes = [];
  final List<int> sentKeysyms = [];
  int listWindowsCalls = 0;
  int readCalls = 0;
  final StreamController<X11Event> controller = StreamController.broadcast();
  X11Exception? failure;
  X11Exception? nextWriteFailure;
  bool keyInjectionSupported = true;
  bool closed = false;

  @override
  int get rootWindow => root;

  @override
  Stream<X11Event> get events => controller.stream;

  void _check() {
    if (failure case final error?) throw error;
  }

  @override
  Future<List<X11Window>> listWindows() async {
    listWindowsCalls++;
    _check();
    return List.of(windows);
  }

  @override
  Future<List<int>?> readCardinals(int window, String property) async {
    readCalls++;
    _check();
    return properties[(window, property)];
  }

  @override
  Future<void> writeCardinals(
    int window,
    String property,
    List<int> values,
  ) async {
    if (nextWriteFailure case final error?) {
      nextWriteFailure = null;
      throw error;
    }
    _check();
    properties[(window, property)] = values;
    writes.add((window, property, values));
  }

  @override
  Future<bool> supportsKeyInjection() async {
    _check();
    return keyInjectionSupported;
  }

  @override
  Future<void> sendKeysym(int keysym) async {
    _check();
    sentKeysyms.add(keysym);
  }

  @override
  Future<void> close() async => closed = true;

  int? baselayer() =>
      properties[(root, 'GAMESCOPECTRL_BASELAYER_APPID')]?.first;
}

void main() {
  late _FakeX11 x11;
  late GamescopeCompositor compositor;

  setUp(() {
    x11 = _FakeX11();
    compositor = GamescopeCompositor(x11: x11, launcherPid: _launcherPid);
  });

  test(
    'findWindow trouve la fenêtre par PID et lui attribue un appid',
    () async {
      x11.windows.addAll(const [
        X11Window(id: 10, pid: 5),
        X11Window(id: 11, pid: 42),
      ]);
      final window = await compositor.findWindow({41, 42});
      expect(window?.id, 11);
      expect(window?.pid, 42);
      final appId = x11.properties[(11, 'STEAM_GAME')]!.single;
      expect(appId, inInclusiveRange(0x7F000001, 0x7FFFFFFF));
      expect(x11.properties.containsKey((10, 'STEAM_GAME')), isFalse);
      expect(await compositor.findWindow({999}), isNull);
    },
  );

  test(
    'appids uniques et stables, dans la plage sans collision Steam',
    () async {
      x11.windows.addAll(const [
        X11Window(id: 10, pid: 1),
        X11Window(id: 11, pid: 2),
      ]);
      await compositor.findWindow({1});
      await compositor.findWindow({2});
      await compositor.findWindow({1});
      final a = x11.properties[(10, 'STEAM_GAME')]!.single;
      final b = x11.properties[(11, 'STEAM_GAME')]!.single;
      expect(a, isNot(b));
      expect(a, isNot(gamescopeLauncherAppId));
      expect(x11.writes.where((w) => w.$2 == 'STEAM_GAME'), hasLength(2));
      expect(gamescopeLauncherAppId, lessThan(0x80000000));
    },
  );

  test('un appid Steam existant est conservé', () async {
    x11.windows.add(const X11Window(id: 10, pid: 1));
    x11.properties[(10, 'STEAM_GAME')] = [730];
    await compositor.findWindow({1});
    await compositor.presentApplication(10, fullscreen: true);
    expect(x11.properties[(10, 'STEAM_GAME')], [730]);
    expect(x11.baselayer(), 730);
  });

  test('BASELAYER suit chaque transition', () async {
    x11.windows.addAll(const [
      X11Window(id: 10, pid: 1),
      X11Window(id: _launcherPid, pid: _launcherPid),
    ]);
    await compositor.findWindow({1});
    final appId = x11.properties[(10, 'STEAM_GAME')]!.single;

    await compositor.presentApplication(10, fullscreen: true);
    expect(x11.baselayer(), appId);

    await compositor.showLauncher();
    expect(x11.baselayer(), gamescopeLauncherAppId);
    expect(x11.properties[(_launcherPid, 'STEAM_GAME')], [
      gamescopeLauncherAppId,
    ]);

    await compositor.showApplication(10);
    expect(x11.baselayer(), appId);

    await compositor.showLauncher();
    await compositor.showApplication(null);
    expect(x11.baselayer(), appId);
  });

  test('showApplication(null) sans application connue échoue', () {
    expect(
      compositor.showApplication(null),
      throwsA(isA<CompositorException>()),
    );
  });

  test(
    'showLauncher ignore la fenêtre overlay et échoue sans fenêtre',
    () async {
      expect(compositor.showLauncher(), throwsA(isA<CompositorException>()));
      x11.windows.add(const X11Window(id: 7, pid: _launcherPid));
      x11.properties[(7, 'STEAM_OVERLAY')] = [0];
      await expectLater(
        compositor.showLauncher(),
        throwsA(isA<CompositorException>()),
      );
      expect(x11.properties.containsKey((7, 'STEAM_GAME')), isFalse);
    },
  );

  test('une erreur X est traduite en CompositorException', () async {
    x11.windows.add(const X11Window(id: 10, pid: 1));
    x11.failure = const X11Exception('boom');
    expect(compositor.findWindow({1}), throwsA(isA<CompositorException>()));
    expect(
      compositor.presentApplication(10, fullscreen: true),
      throwsA(
        isA<CompositorException>().having(
          (e) => e.message,
          'message',
          contains('boom'),
        ),
      ),
    );
    expect(compositor.showLauncher(), throwsA(isA<CompositorException>()));
    expect(compositor.showApplication(10), throwsA(isA<CompositorException>()));
  });

  test('wakeDisplay est sans effet et close ferme la session', () async {
    await compositor.wakeDisplay();
    expect(x11.writes, isEmpty);
    await compositor.close();
    expect(x11.closed, isTrue);
  });

  test('la fenêtre qui remplace celle du jeu garde son appid', () async {
    final sub = compositor.onWindow.listen((_) {});
    x11.windows.add(const X11Window(id: 11, pid: 42));
    final window = await compositor.findWindow({42});
    await compositor.presentApplication(window!.id, fullscreen: true);
    final appId = x11.baselayer();

    // Wine détruit son écran de démarrage et ouvre la fenêtre du jeu.
    x11.controller.add(const X11Event(X11EventKind.windowDestroyed, 11));
    x11.properties[(12, '_NET_WM_PID')] = [42];
    x11.controller.add(const X11Event(X11EventKind.windowCreated, 12));
    // Une fenêtre d'un autre processus n'hérite de rien.
    x11.properties[(13, '_NET_WM_PID')] = [7];
    x11.controller.add(const X11Event(X11EventKind.windowCreated, 13));
    await Future<void>.delayed(Duration.zero);

    expect(x11.properties[(12, 'STEAM_GAME')], [appId]);
    expect(x11.properties.containsKey((13, 'STEAM_GAME')), isFalse);
    await sub.cancel();
  });

  test('échec écriture appid sur fenêtre de remplacement : non annoncée et '
      'non mise en cache', () async {
    final events = <CompositorWindowEvent>[];
    final sub = compositor.onWindow.listen(events.add);
    x11.windows.add(const X11Window(id: 11, pid: 42));
    final window = await compositor.findWindow({42});
    await compositor.presentApplication(window!.id, fullscreen: true);
    final appId = x11.baselayer();

    // La fenêtre de remplacement disparaît avant l'écriture de STEAM_GAME.
    x11.properties[(12, '_NET_WM_PID')] = [42];
    x11.nextWriteFailure = const X11Exception('BadWindow');
    x11.controller.add(const X11Event(X11EventKind.windowCreated, 12));
    await Future<void>.delayed(Duration.zero);
    expect(events, isEmpty);

    // Un second événement pour la même fenêtre (ou une nouvelle lecture) doit
    // toujours pouvoir l'annoncer puisqu'elle n'a pas été ajoutée à _announced.
    x11.controller.add(
      const X11Event(X11EventKind.propertyChanged, 12, property: '_NET_WM_PID'),
    );
    await Future<void>.delayed(Duration.zero);
    expect(events, hasLength(1));
    expect(events.single.change, CompositorWindowChange.opened);
    expect(events.single.window.id, 12);
    expect(x11.properties[(12, 'STEAM_GAME')], [appId]);
    await sub.cancel();
  });

  test('supportsKeyInjection route vers la session active', () async {
    final second = _FakeX11(77)..keyInjectionSupported = false;
    final groupCompositor = GamescopeCompositor(
      x11: x11,
      applicationSessions: [second],
      launcherPid: _launcherPid,
    );
    expect(await groupCompositor.supportsKeyInjection(), isTrue);

    second.windows.add(const X11Window(id: 10, pid: 42));
    final window = await groupCompositor.findWindow({42});
    await groupCompositor.presentApplication(window!.id, fullscreen: true);
    expect(await groupCompositor.supportsKeyInjection(), isFalse);
    await groupCompositor.close();
  });

  test('une fenêtre adoptée prend l\'appid de l\'application et la relaie '
      'à sa fermeture', () async {
    final sub = compositor.onWindow.listen((_) {});
    Future<void> flush() => Future<void>.delayed(Duration.zero);
    x11.windows.add(const X11Window(id: 11, pid: 42));
    final window = await compositor.findWindow({42});
    await compositor.presentApplication(window!.id, fullscreen: true);
    final appId = x11.baselayer();

    // Le frontend d'une AppImage (pid 42) lance le jeu (pid 43).
    x11.properties[(12, '_NET_WM_PID')] = [43];
    x11.controller.add(const X11Event(X11EventKind.windowCreated, 12));
    await flush();
    expect(x11.properties.containsKey((12, 'STEAM_GAME')), isFalse);

    await compositor.adoptApplicationWindow(12);
    expect(x11.properties[(12, 'STEAM_GAME')], [appId]);
    // La base layer ne bouge pas : le jeu s'affiche parce qu'il partage
    // l'appid, pas parce qu'on a basculé.
    expect(x11.baselayer(), appId);

    // Le jeu se ferme : le frontend redevient la fenêtre de l'application.
    x11.controller.add(const X11Event(X11EventKind.windowDestroyed, 12));
    await flush();
    await compositor.showApplication(null);
    expect(x11.baselayer(), appId);
    await sub.cancel();
  });

  test('adoptApplicationWindow sans application présentée échoue', () {
    expect(
      compositor.adoptApplicationWindow(12),
      throwsA(isA<CompositorException>()),
    );
  });

  test('les événements X11 sont traduits', () async {
    final events = <CompositorWindowEvent>[];
    final sub = compositor.onWindow.listen(events.add);
    Future<void> flush() => Future<void>.delayed(Duration.zero);

    // Création sans PID : rien tant que le PID n'est pas posé.
    x11.controller.add(const X11Event(X11EventKind.windowCreated, 20));
    await flush();
    expect(events, isEmpty);

    x11.properties[(20, '_NET_WM_PID')] = [55];
    x11.controller.add(
      const X11Event(X11EventKind.propertyChanged, 20, property: '_NET_WM_PID'),
    );
    await flush();
    expect(events.single.change, CompositorWindowChange.opened);
    expect(events.single.window.id, 20);
    expect(events.single.window.pid, 55);

    // Focus : propriété de la racine.
    x11.properties[(_root, 'GAMESCOPE_FOCUSED_WINDOW')] = [20];
    x11.controller.add(
      const X11Event(
        X11EventKind.propertyChanged,
        _root,
        property: 'GAMESCOPE_FOCUSED_WINDOW',
      ),
    );
    await flush();
    expect(events.last.change, CompositorWindowChange.focused);
    expect(events.last.window.id, 20);
    expect(events.last.window.pid, 55);

    x11.controller.add(const X11Event(X11EventKind.windowDestroyed, 20));
    await flush();
    expect(events.last.change, CompositorWindowChange.closed);
    expect(events.last.window.pid, 55);

    // Une fenêtre jamais annoncée ne produit pas de `closed`.
    final count = events.length;
    x11.controller.add(const X11Event(X11EventKind.windowDestroyed, 99));
    await flush();
    expect(events, hasLength(count));
    await sub.cancel();
  });

  test(
    'onWindow est un flux broadcast unique sans double traduction',
    () async {
      expect(identical(compositor.onWindow, compositor.onWindow), isTrue);
      final eventsA = <CompositorWindowEvent>[];
      final eventsB = <CompositorWindowEvent>[];
      final subA = compositor.onWindow.listen(eventsA.add);
      final subB = compositor.onWindow.listen(eventsB.add);

      x11.properties[(30, '_NET_WM_PID')] = [77];
      x11.controller.add(const X11Event(X11EventKind.windowCreated, 30));
      await Future<void>.delayed(Duration.zero);

      expect(x11.readCalls, 1);
      expect(eventsA, hasLength(1));
      expect(eventsB, hasLength(1));
      expect(eventsA.single.window.id, 30);
      expect(eventsB.single.window.id, 30);
      await subA.cancel();
      await subB.cancel();
    },
  );

  test(
    'findWindow permet de suivre windowDestroyed et libérer la fenêtre',
    () async {
      final events = <CompositorWindowEvent>[];
      final sub = compositor.onWindow.listen(events.add);
      x11.windows.add(const X11Window(id: 15, pid: 42));
      await compositor.findWindow({42});

      x11.controller.add(const X11Event(X11EventKind.windowDestroyed, 15));
      await Future<void>.delayed(Duration.zero);
      expect(events.single.change, CompositorWindowChange.closed);
      expect(events.single.window.id, 15);
      expect(events.single.window.pid, 42);

      // Une fois fermée, la fenêtre n'est plus résolue par le focus.
      x11.properties[(_root, 'GAMESCOPE_FOCUSED_WINDOW')] = [15];
      x11.controller.add(
        const X11Event(
          X11EventKind.propertyChanged,
          _root,
          property: 'GAMESCOPE_FOCUSED_WINDOW',
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));
      await sub.cancel();
    },
  );

  test('showLauncher met en cache la fenêtre et l\'invalide sur destruction '
      'ou erreur', () async {
    final sub = compositor.onWindow.listen((_) {});
    x11.windows.add(const X11Window(id: 50, pid: _launcherPid));

    await compositor.showLauncher();
    expect(x11.listWindowsCalls, 1);
    expect(x11.readCalls, 1);

    // Deuxième appel : cache hit, aucune re-énumération ni lecture X11.
    await compositor.showLauncher();
    expect(x11.listWindowsCalls, 1);
    expect(x11.readCalls, 1);

    // Destruction de la fenêtre : cache invalidé.
    x11.windows
      ..clear()
      ..add(const X11Window(id: 51, pid: _launcherPid));
    x11.controller.add(const X11Event(X11EventKind.windowDestroyed, 50));
    await Future<void>.delayed(Duration.zero);

    await compositor.showLauncher();
    expect(x11.listWindowsCalls, 2);
    expect(x11.properties[(51, 'STEAM_GAME')], [gamescopeLauncherAppId]);

    // Erreur d'écriture sur la fenêtre en cache : invalidation + recherche.
    x11.windows
      ..clear()
      ..add(const X11Window(id: 52, pid: _launcherPid));
    x11.nextWriteFailure = const X11Exception('BadWindow');
    await compositor.showLauncher();
    expect(x11.listWindowsCalls, 3);
    expect(x11.properties[(52, 'STEAM_GAME')], [gamescopeLauncherAppId]);
    await sub.cancel();
  });

  test('un id de fenêtre avec index de session invalide lève '
      'CompositorException', () async {
    expect(
      compositor.presentApplication((5 << 32) | 10, fullscreen: true),
      throwsA(isA<CompositorException>()),
    );
    expect(
      compositor.presentApplication(-1, fullscreen: true),
      throwsA(isA<CompositorException>()),
    );
  });

  group('second Xwayland', () {
    late _FakeX11 second;
    const secondShift = 1 << 32;

    setUp(() {
      // Mêmes ids X que la session principale : collision volontaire.
      second = _FakeX11(77);
      compositor = GamescopeCompositor(
        x11: x11,
        applicationSessions: [second],
        launcherPid: _launcherPid,
      );
    });

    test('fenêtre trouvée par PID, appid posé sur sa session', () async {
      x11.windows.add(const X11Window(id: 10, pid: 5));
      second.windows.add(const X11Window(id: 10, pid: 42));
      final window = await compositor.findWindow({42});
      expect(window?.id, secondShift | 10);
      expect(window?.pid, 42);
      expect(second.properties[(10, 'STEAM_GAME')], isNotNull);
      expect(x11.properties.containsKey((10, 'STEAM_GAME')), isFalse);
    });

    test('ids qualifiés sans collision', () async {
      x11.windows.add(const X11Window(id: 10, pid: 1));
      second.windows.add(const X11Window(id: 10, pid: 2));
      final a = await compositor.findWindow({1});
      final b = await compositor.findWindow({2});
      expect(a?.id, isNot(b?.id));
    });

    test('la base layer est écrite sur la racine principale', () async {
      second.properties[(10, 'STEAM_GAME')] = [2868840];
      second.windows.add(const X11Window(id: 10, pid: 42));
      final window = await compositor.findWindow({42});
      await compositor.presentApplication(window!.id, fullscreen: true);
      expect(x11.baselayer(), 2868840);
      expect(
        second.properties.containsKey((77, 'GAMESCOPECTRL_BASELAYER_APPID')),
        isFalse,
      );
    });

    test('événements de la session secondaire traduits', () async {
      final events = <CompositorWindowEvent>[];
      final sub = compositor.onWindow.listen(events.add);
      second.properties[(20, '_NET_WM_PID')] = [55];
      second.controller.add(const X11Event(X11EventKind.windowCreated, 20));
      await Future<void>.delayed(Duration.zero);
      expect(events.single.change, CompositorWindowChange.opened);
      expect(events.single.window.id, secondShift | 20);

      // Focus gamescope : id X brut, rapproché de la fenêtre connue.
      x11.properties[(_root, 'GAMESCOPE_FOCUSED_WINDOW')] = [20];
      x11.controller.add(
        const X11Event(
          X11EventKind.propertyChanged,
          _root,
          property: 'GAMESCOPE_FOCUSED_WINDOW',
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(events.last.change, CompositorWindowChange.focused);
      expect(events.last.window.id, secondShift | 20);

      // La racine secondaire ne produit pas d'événement de focus.
      final count = events.length;
      second.controller.add(
        const X11Event(
          X11EventKind.propertyChanged,
          77,
          property: 'GAMESCOPE_FOCUSED_WINDOW',
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(count));
      await sub.cancel();
    });

    test(
      'focus sur un xid inconnu ignoré, flux unique fermé par close',
      () async {
        expect(
          identical(compositor.onWindow.isBroadcast, true) ||
              compositor.onWindow.isBroadcast,
          isTrue,
        );
        final events = <CompositorWindowEvent>[];
        final sub = compositor.onWindow.listen(events.add);
        x11.properties[(_root, 'GAMESCOPE_FOCUSED_WINDOW')] = [999];
        x11.controller.add(
          const X11Event(
            X11EventKind.propertyChanged,
            _root,
            property: 'GAMESCOPE_FOCUSED_WINDOW',
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(events, isEmpty);
        final done = Completer<void>();
        final sub2 = compositor.onWindow.listen(null, onDone: done.complete);
        await compositor.close();
        await done.future;
        await sub.cancel();
        await sub2.cancel();
      },
    );

    test('focus : un xid du serveur secondaire n\'est pas pris pour la '
        'session 0 (A3)', () async {
      final events = <CompositorWindowEvent>[];
      final sub = compositor.onWindow.listen(events.add);
      Future<void> focus(int xid) async {
        x11.properties[(_root, 'GAMESCOPE_FOCUSED_WINDOW')] = [xid];
        x11.controller.add(
          const X11Event(
            X11EventKind.propertyChanged,
            _root,
            property: 'GAMESCOPE_FOCUSED_WINDOW',
          ),
        );
        await Future<void>.delayed(Duration.zero);
      }

      // Une fenêtre connue sur chaque serveur, xids différents.
      x11.properties[(10, '_NET_WM_PID')] = [1];
      x11.controller.add(const X11Event(X11EventKind.windowCreated, 10));
      second.properties[(20, '_NET_WM_PID')] = [2];
      second.controller.add(const X11Event(X11EventKind.windowCreated, 20));
      await Future<void>.delayed(Duration.zero);
      events.clear();

      await focus(20);
      expect(events.single.change, CompositorWindowChange.focused);
      expect(events.single.window.id, secondShift | 20);
      expect(events.single.window.pid, 2);
      expect(events.single.window.id, isNot(20));

      await focus(10);
      expect(events.last.window.id, 10);
      expect(events.last.window.pid, 1);

      // Xid connu d'aucun serveur : aucun faux id de session 0.
      final count = events.length;
      await focus(30);
      expect(events, hasLength(count));

      // Fenêtre secondaire détruite : son xid n'est plus résolu.
      second.controller.add(const X11Event(X11EventKind.windowDestroyed, 20));
      await Future<void>.delayed(Duration.zero);
      final afterClose = events.length;
      await focus(20);
      expect(events, hasLength(afterClose));
      await sub.cancel();
    });

    test('close ferme toutes les sessions', () async {
      await compositor.close();
      expect(x11.closed && second.closed, isTrue);
    });
  });

  test('second Xwayland : sélection par environnement', () {
    bool exists(String path) => path == '/tmp/.X11-unix/X1';
    const env = {'DISPLAY': ':0', 'STEAM_MULTIPLE_XWAYLANDS': '1'};
    expect(nextXwaylandDisplay(env, exists), ':1');
    expect(nextXwaylandDisplay(env, (_) => false), isNull);
    expect(nextXwaylandDisplay({'DISPLAY': ':0'}, exists), isNull);
    expect(
      nextXwaylandDisplay({'STEAM_MULTIPLE_XWAYLANDS': '1'}, exists),
      isNull,
    );
  });

  test('sélection du compositeur par variables d\'environnement', () {
    CompositorConnector select(Map<String, String> environment) {
      final container = ProviderContainer(
        overrides: [
          compositorEnvironmentProvider.overrideWithValue(environment),
        ],
      );
      addTearDown(container.dispose);
      return container.read(compositorConnectorProvider);
    }

    expect(
      select({
        'GAMESCOPE_WAYLAND_DISPLAY': 'gamescope-0',
        'SWAYSOCK': '/run/sway.sock',
      }),
      isA<GamescopeConnector>(),
    );
    expect(select({'SWAYSOCK': '/run/sway.sock'}), isA<SwayConnector>());
    expect(select({'GAMESCOPE_WAYLAND_DISPLAY': ''}), isA<SwayConnector>());
    expect(select(const {}), isA<SwayConnector>());
  });

  group('GamescopeConnector', () {
    GamescopeConnector connector(X11SessionOpener open) => GamescopeConnector(
      environment: const {'DISPLAY': ':0', 'STEAM_MULTIPLE_XWAYLANDS': '1'},
      openSession: open,
      launcherPid: _launcherPid,
      socketExists: (_) => true,
    );

    test('opens both Xwaylands and closes them together', () async {
      final sessions = <String?, _FakeX11>{};
      final connection = await connector(
        ({display}) async => sessions[display] = _FakeX11(),
      ).connectWithWarnings();
      expect(sessions.keys, [null, ':1']);
      expect(connection.warnings, isEmpty);
      await connection.compositor.close();
      expect(sessions.values.every((session) => session.closed), isTrue);
    });

    test(
      'works without the second Xwayland and records a typed warning',
      () async {
        final primary = _FakeX11();
        final connection = await connector(
          ({display}) async =>
              display == null ? primary : throw const X11Exception('refused'),
        ).connectWithWarnings();
        expect(connection.warnings, [
          CompositorWarning.secondaryXwaylandUnavailable,
        ]);
        await connection.compositor.close();
        expect(primary.closed, isTrue);
      },
    );

    test('emits no warning when a single Xwayland is configured', () async {
      final primary = _FakeX11();
      final single = GamescopeConnector(
        environment: const {'DISPLAY': ':0'},
        openSession: ({display}) async => primary,
        launcherPid: _launcherPid,
        socketExists: (_) => true,
      );
      final connection = await single.connectWithWarnings();
      expect(connection.warnings, isEmpty);
      await connection.compositor.close();
    });

    test('a refused primary session is a CompositorException', () {
      expect(
        connector(
          ({display}) async => throw const X11Exception('no server'),
        ).connect(),
        throwsA(isA<CompositorException>()),
      );
    });

    test(
      'compositorBootProvider surfaces secondary Xwayland warnings and structured failure',
      () async {
        final primary = _FakeX11();
        final okContainer = ProviderContainer(
          overrides: [
            compositorConnectorProvider.overrideWithValue(
              connector(
                ({display}) async => display == null
                    ? primary
                    : throw const X11Exception('refused'),
              ),
            ),
          ],
        );
        addTearDown(okContainer.dispose);

        final boot = await okContainer.read(compositorBootProvider.future);
        expect(boot, isA<CompositorBootSuccess>());
        expect(boot.warnings, [CompositorWarning.secondaryXwaylandUnavailable]);
        expect(okContainer.read(compositorBootWarningsProvider), [
          CompositorWarning.secondaryXwaylandUnavailable,
        ]);
        expect(okContainer.read(compositorBootFailureProvider), isNull);

        final failContainer = ProviderContainer(
          overrides: [
            compositorConnectorProvider.overrideWithValue(
              connector(
                ({display}) async => throw const X11Exception('no server'),
              ),
            ),
          ],
        );
        addTearDown(failContainer.dispose);

        final failed = await failContainer.read(compositorBootProvider.future);
        expect(failed, isA<CompositorBootFailure>());
        final failure = failed as CompositorBootFailure;
        expect(failure.reasonKey, CompositorBootFailure.defaultReasonKey);
        expect(failure.detail, 'gamescope: no server');
        expect(failContainer.read(compositorBootFailureProvider), failure);
        expect(failContainer.read(compositorBootWarningsProvider), isEmpty);
      },
    );
  });
}
