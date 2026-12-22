import 'dart:async';

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_inputplumber/launcher_input_inputplumber.dart';
import 'package:test/test.dart';

class FakeSource implements InputPlumberSource {
  FakeSource() {
    addTearDown(closeSinks);
  }

  /// Closes what this fake created.
  Future<void> closeSinks() async {
    await controller.close();
    await links.close();
  }

  final controller = StreamController<InputPlumberEvent>.broadcast();
  final modes = <int>[];
  final activations = <InterceptActivation>[];
  int initial = InterceptMode.pass;
  bool failSet = false;
  bool closed = false;

  @override
  Future<String?> deviceName() async => 'Lenovo Legion Go';
  @override
  Future<int> readInterceptMode() async => initial;
  @override
  Future<void> setInterceptMode(int mode) async {
    if (failSet) throw const InputPlumberException('refused');
    modes.add(mode);
  }

  @override
  Future<void> setInterceptActivation(InterceptActivation a) async =>
      activations.add(a);
  final targets = <List<String>>[];
  @override
  Future<void> setTargetDevices(List<String> types) async => targets.add(types);
  @override
  Stream<InputPlumberEvent> get events => controller.stream;
  @override
  Future<void> close() async => closed = true;

  final links = StreamController<InputPlumberLink>.broadcast();
  List<String>? current;
  int refreshes = 0;
  @override
  Stream<InputPlumberLink> get link => links.stream;
  @override
  Future<List<String>?> readTargetDevices() async => current;
  @override
  Future<void> refresh() async => refreshes++;
}

/// Service qui redémarre : réglages d'origine, et absent tant que [gone].
class RestartSource extends FakeSource {
  int mode = 0;
  bool gone = false;
  int refusals = 0;

  void _check() {
    if (gone) throw const InputPlumberException('ServiceUnknown');
  }

  @override
  Future<int> readInterceptMode() async {
    _check();
    return mode;
  }

  @override
  Future<void> setInterceptMode(int value) async {
    _check();
    await super.setInterceptMode(value);
    mode = value;
  }

  @override
  Future<void> setTargetDevices(List<String> types) async {
    _check();
    if (refusals > 0) {
      refusals--;
      throw const InputPlumberException('refused');
    }
    await super.setTargetDevices(types);
    current = types;
  }

  @override
  Future<List<String>?> readTargetDevices() async => gone ? null : current;

  @override
  Future<void> refresh() async {
    _check();
    await super.refresh();
  }

  void reset() {
    mode = 0;
    current = ['xbox-elite', 'keyboard', 'mouse'];
    modes.clear();
    targets.clear();
  }
}

class FakeTimer implements Timer {
  FakeTimer(this.delay, this.call);

  final Duration delay;
  final void Function() call;
  bool cancelled = false;
  bool fired = false;

  @override
  void cancel() => cancelled = true;
  @override
  bool get isActive => !cancelled && !fired;
  @override
  int get tick => 0;
}

class FakeClock {
  final timers = <FakeTimer>[];

  Timer call(Duration delay, void Function() run) {
    final timer = FakeTimer(delay, run);
    timers.add(timer);
    return timer;
  }

  List<FakeTimer> get pending => timers.where((t) => t.isActive).toList();

  Future<void> next() async {
    final timer = pending.single..fired = true;
    timer.call();
    await pump();
  }

  Future<void> drain() async {
    while (pending.isNotEmpty) {
      await next();
    }
  }
}

Future<void> pump() => Future<void>.delayed(Duration.zero);

class FakePassive implements PassiveKeySource {
  FakePassive() {
    addTearDown(closeSinks);
  }

  /// Closes what this fake created.
  Future<void> closeSinks() => controller.close();

  final controller = StreamController<NavEvent>.broadcast();
  bool closed = false;
  @override
  Stream<NavEvent> get events => controller.stream;
  @override
  Future<void> close() async => closed = true;
}

void main() {
  test('actions ui_* → navigation normalisée', () {
    NavKey? nav(String a) =>
        (translateInputPlumberAction(a) as NavTranslation?)?.key;
    expect(nav('ui_up'), NavKey.up);
    expect(nav('ui_down'), NavKey.down);
    expect(nav('ui_left'), NavKey.left);
    expect(nav('ui_right'), NavKey.right);
    expect(nav('ui_accept'), NavKey.a);
    expect(nav('ui_back'), NavKey.b);
    expect(nav('ui_action'), NavKey.x);
    expect(nav('ui_context'), NavKey.y);
    expect(nav('ui_l1'), NavKey.l);
    expect(nav('ui_r1'), NavKey.r);
    expect(nav('ui_option'), NavKey.plus);
    expect(nav('ui_select'), NavKey.minus);
    expect(nav('ui_quick'), NavKey.quickMenu);
    expect(nav('ui_volume_up'), NavKey.volumeUp);
    expect(nav('ui_volume_down'), NavKey.volumeDown);
    expect(translateInputPlumberAction('ui_guide'), isA<GuideTranslation>());
    expect(translateInputPlumberAction('ui_l2'), isNull);
    expect(translateInputPlumberAction('none'), isNull);
  });

  test('événements : navigation, relâchement, Guide', () async {
    final src = FakeSource();
    final svc = InputPlumberInputService(source: src);
    await svc.start([Binding.defaultGuide]);
    final keys = <NavEvent>[];
    final guides = <Binding>[];
    svc.onKey.listen(keys.add);
    svc.onGuide.listen(guides.add);
    src.controller
      ..add(const InputPlumberEvent('ui_accept', 1))
      ..add(const InputPlumberEvent('ui_accept', 0))
      ..add(const InputPlumberEvent('ui_quick', 1))
      ..add(const InputPlumberEvent('ui_guide', 1))
      ..add(const InputPlumberEvent('ui_guide', 0));
    await Future<void>.delayed(Duration.zero);
    expect(keys.map((e) => (e.key, e.pressed)), [
      (NavKey.a, true),
      (NavKey.a, false),
      (NavKey.quickMenu, true),
    ]);
    expect(guides, [Binding.defaultGuide]);
    expect(svc.currentDevices.single.name, 'Lenovo Legion Go');
    // Manette lisible sans Steam, posée une fois au démarrage.
    expect(src.targets, [
      ['xb360', 'keyboard', 'mouse'],
    ]);
    await svc.dispose();
  });

  test(
      'InterceptMode : always au lancement, pass pendant une appli, '
      'always pendant l\'isolation, mode initial rétabli', () async {
    final src = FakeSource();
    final svc = InputPlumberInputService(source: src);
    await svc.start([]);
    expect(src.modes, [InterceptMode.always]);

    await svc.setApplicationForeground(foreground: true);
    expect(src.modes.last, InterceptMode.pass);
    // InputPlumber keeps a single activation: the Guide, never overwritten.
    expect(src.activations.map((a) => a.target), [
      'Gamepad:Button:Guide',
    ]);

    final acquired = await svc.acquireIsolation();
    expect(acquired.acquired, isTrue);
    expect(src.modes.last, InterceptMode.always);
    expect(svc.isolationState, InputIsolationState.acquired);

    final stale = await svc.releaseIsolation(generation: 99);
    expect(stale.code, InputIsolationResultCode.staleGeneration);
    expect(src.modes.last, InterceptMode.always);

    final released = await svc.releaseIsolation(
      generation: acquired.generation,
    );
    expect(released.released, isTrue);
    expect(src.modes.last, InterceptMode.pass);

    await svc.setApplicationForeground(foreground: false);
    expect(src.modes.last, InterceptMode.always);

    await svc.dispose();
    expect(src.modes.last, InterceptMode.pass); // mode initial
    expect(src.closed, isTrue);
  });

  test('échec D-Bus : isolation refusée, erreur signalée', () async {
    final src = FakeSource();
    final svc = InputPlumberInputService(source: src);
    final errors = <String>[];
    svc.onError.listen(errors.add);
    src.failSet = true;
    await svc.start([]);
    await Future<void>.delayed(Duration.zero);
    expect(errors, isNotEmpty);
    final r = await svc.acquireIsolation();
    expect(r.code, InputIsolationResultCode.failed);
    expect(r.message, contains('refused'));
    await svc.dispose();
  });

  test('rebonds du bouton Legion droit : un clic reste un clic', () async {
    final src = FakeSource();
    final passive = FakePassive();
    var now = Duration.zero;
    final svc = InputPlumberInputService(
      source: src,
      passiveKeys: passive,
      elapsed: () => now,
    );
    final presses = <NavKey>[];
    var releases = 0;
    svc.onKey.listen((e) => e.pressed ? presses.add(e.key) : releases++);
    var guides = 0;
    svc.onGuide.listen((_) => guides++);
    await svc.start([Binding.defaultGuide]);

    Future<void> send(String action, List<int> gaps) async {
      var value = 1.0;
      for (final gap in gaps) {
        now += Duration(milliseconds: gap);
        src.controller.add(InputPlumberEvent(action, value));
        await pumpEventQueue();
        value = 1 - value;
      }
    }

    // Un seul clic, tel qu'il a été relevé sur la console.
    await send('ui_quick', [1000, 15, 7, 7, 9, 72, 12, 37]);
    expect(presses, [NavKey.quickMenu]);
    expect(releases, 1);

    // Les appuis les plus rapides relevés passent tous.
    presses.clear();
    await send('ui_quick', [856, 72, 76, 72, 79, 80]);
    expect(presses, hasLength(3));

    await send('ui_guide', [1000, 15, 7, 60]);
    expect(guides, 1);

    // Un autre bouton n'est pas concerné.
    presses.clear();
    await send('ui_accept', [5, 50]);
    expect(presses, [NavKey.a]);

    // En jeu : l'appui vient de la manette virtuelle, le rebond du D-Bus.
    presses.clear();
    await svc.setApplicationForeground(foreground: true);
    now += const Duration(seconds: 1);
    passive.controller.add(const NavEvent(NavKey.quickMenu, pressed: true));
    await pumpEventQueue();
    now += const Duration(milliseconds: 15);
    passive.controller.add(const NavEvent(NavKey.quickMenu, pressed: false));
    await pumpEventQueue();
    await send('ui_quick', [10, 60]);
    expect(presses, [NavKey.quickMenu]);
    await svc.dispose();
  });

  test('touches passives : volume toujours, bouton droit seulement en jeu',
      () async {
    final src = FakeSource();
    final passive = FakePassive();
    final svc = InputPlumberInputService(source: src, passiveKeys: passive);
    await svc.start([Binding.defaultGuide]);
    final keys = <NavKey>[];
    svc.onKey.listen((e) => keys.add(e.key));
    Future<void> press(NavKey k) async {
      passive.controller.add(NavEvent(k, pressed: true));
      await Future<void>.delayed(Duration.zero);
    }

    // Launcher au premier plan : le Guide de la manette virtuelle n'est pas
    // le bouton droit (InputPlumber l'envoie déjà par D-Bus).
    await press(NavKey.quickMenu);
    await press(NavKey.volumeUp);
    expect(keys, [NavKey.volumeUp]);

    await svc.setApplicationForeground(foreground: true);
    await press(NavKey.quickMenu);
    await press(NavKey.volumeDown);
    expect(keys, [NavKey.volumeUp, NavKey.quickMenu, NavKey.volumeDown]);

    // Menu ouvert au-dessus du jeu : InputPlumber capte tout à nouveau.
    await svc.acquireIsolation();
    await press(NavKey.quickMenu);
    expect(keys.last, NavKey.volumeDown);

    await svc.dispose();
    expect(passive.closed, isTrue);
  });

  group('redémarrage d\'InputPlumber', () {
    late RestartSource src;
    late FakeClock clock;
    late InputPlumberInputService svc;
    late List<String> errors;
    late List<NavEvent> keys;

    setUp(() async {
      src = RestartSource();
      clock = FakeClock();
      svc = InputPlumberInputService(source: src, delayed: clock.call);
      errors = [];
      keys = [];
      svc.onError.listen(errors.add);
      svc.onKey.listen(keys.add);
      await svc.start([]);
    });

    tearDown(() => svc.dispose());

    Future<void> link(InputPlumberLink value) async {
      src.links.add(value);
      await pump();
    }

    Future<void> restart() async {
      await link(InputPlumberLink.lost);
      src.reset();
      await link(InputPlumberLink.returned);
    }

    test('à l\'accueil : cibles puis mode 2, après une attente', () async {
      await restart();
      expect(src.targets, isEmpty);
      expect(clock.pending.single.delay, svc.settleDelay);
      await clock.drain();
      expect(src.targets, [
        ['xb360', 'keyboard', 'mouse'],
      ]);
      expect(src.modes, [InterceptMode.always]);
      expect(src.refreshes, 2);
      expect(errors, isEmpty);
    });

    test('en jeu : mode 1 et activation reposés', () async {
      await svc.setApplicationForeground(foreground: true);
      src.activations.clear();
      await restart();
      await clock.drain();
      expect(src.mode, InterceptMode.pass);
      expect(src.activations, hasLength(1));
      expect(src.current, svc.targetDevices);
    });

    test('en jeu : un Guide pendant la relecture n\'est pas annulé', () async {
      await svc.setApplicationForeground(foreground: true);
      await restart();
      await clock.next();
      src.mode = InterceptMode.always;
      await clock.next();
      expect(src.mode, InterceptMode.always);
      expect(clock.pending, isEmpty);
    });

    test('pendant l\'isolation : mode 2, génération conservée', () async {
      await svc.setApplicationForeground(foreground: true);
      final acquired = await svc.acquireIsolation();
      await restart();
      await clock.drain();
      expect(src.mode, InterceptMode.always);
      expect(svc.isolationState, InputIsolationState.acquired);
      final released =
          await svc.releaseIsolation(generation: acquired.generation);
      expect(released.released, isTrue);
      expect(src.mode, InterceptMode.pass);
    });

    test('isolation demandée pendant la coupure : échec net', () async {
      await svc.setApplicationForeground(foreground: true);
      await link(InputPlumberLink.lost);
      src.gone = true;
      final result = await svc.acquireIsolation();
      expect(result.code, InputIsolationResultCode.failed);
      expect(result.generation, 0);
      src
        ..gone = false
        ..reset();
      await link(InputPlumberLink.returned);
      await clock.drain();
      expect(src.mode, InterceptMode.pass);
    });

    test('changement d\'état pendant la coupure : repris, sans erreur',
        () async {
      await link(InputPlumberLink.lost);
      src.gone = true;
      await svc.setApplicationForeground(foreground: true);
      src
        ..gone = false
        ..reset();
      await link(InputPlumberLink.returned);
      await clock.drain();
      expect(src.mode, InterceptMode.pass);
      expect(errors, isEmpty);
    });

    test('manette tardive : réessais jusqu\'à son apparition', () async {
      await link(InputPlumberLink.lost);
      src
        ..reset()
        ..gone = true;
      await link(InputPlumberLink.returned);
      await clock.next();
      await clock.next();
      expect(src.targets, isEmpty);
      src.gone = false;
      await clock.drain();
      expect(src.mode, InterceptMode.always);
      expect(src.current, svc.targetDevices);
      expect(errors, isEmpty);
    });

    test('manette après l\'abandon : une erreur, puis reprise sur signal',
        () async {
      await link(InputPlumberLink.lost);
      src.gone = true;
      await link(InputPlumberLink.returned);
      await clock.drain();
      expect(clock.timers, hasLength(svc.retryDelays.length + 1));
      expect(errors, ['InputPlumber: the controller could not be restored']);
      src
        ..gone = false
        ..reset();
      await link(InputPlumberLink.changed);
      await clock.drain();
      expect(src.mode, InterceptMode.always);
    });

    test('premier essai refusé, puis réussi', () async {
      await link(InputPlumberLink.lost);
      src
        ..reset()
        ..refusals = 1;
      await link(InputPlumberLink.returned);
      await clock.drain();
      expect(src.targets, hasLength(1));
      expect(src.mode, InterceptMode.always);
    });

    test('réglages écrasés par InputPlumber : reposés', () async {
      await restart();
      await clock.next();
      src
        ..mode = 0
        ..current = ['xbox-elite'];
      await clock.drain();
      expect(src.targets, hasLength(2));
      expect(src.mode, InterceptMode.always);
      expect(src.current, svc.targetDevices);
    });

    test('redémarrages rapprochés : une seule reprise', () async {
      await restart();
      await restart();
      await restart();
      expect(clock.pending, hasLength(1));
      await clock.drain();
      expect(src.targets, hasLength(1));
      expect(src.modes, [InterceptMode.always]);
    });

    test('changement sans coupure : ignoré', () async {
      await link(InputPlumberLink.changed);
      expect(clock.timers, isEmpty);
    });

    test('touches enfoncées relâchées à la coupure', () async {
      src.controller.add(const InputPlumberEvent('ui_down', 1));
      await pump();
      await link(InputPlumberLink.lost);
      await link(InputPlumberLink.lost);
      expect(keys.map((e) => (e.key, e.pressed)), [
        (NavKey.down, true),
        (NavKey.down, false),
      ]);
    });

    test('dispose pendant l\'attente : plus aucune écriture', () async {
      await restart();
      final timer = clock.pending.single;
      await svc.dispose();
      expect(timer.cancelled, isTrue);
      expect(src.links.hasListener, isFalse);
      src.modes.clear();
      timer.call();
      await pump();
      expect(src.targets, isEmpty);
      expect(src.modes, isEmpty);
    });
  });
}
