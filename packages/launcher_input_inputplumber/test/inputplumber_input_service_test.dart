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
  bool failTargets = false;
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
  Future<void> setTargetDevices(List<String> types) async {
    targets.add(types);
    if (failTargets) throw const InputPlumberException('timed out');
  }

  String? profilePath = '/usr/share/inputplumber/profiles/default.yaml';
  String? profileYaml = '''
version: 1
kind: DeviceProfile
name: Default
mapping:
  - name: Left Top
    source_event:
      gamepad:
        button: LeftTop
    target_events:
      - gamepad:
          button: LeftPaddle1
''';
  final loadedProfileYamls = <String>[];
  final loadedProfilePaths = <String>[];
  bool failLoadProfile = false;
  @override
  Future<String?> readProfilePath() async => profilePath;
  @override
  Future<String?> readProfileYaml() async => profileYaml;
  @override
  Future<void> loadProfileFromYaml(String yaml) async {
    if (failLoadProfile) throw const InputPlumberException('profile refused');
    loadedProfileYamls.add(yaml);
    profileYaml = yaml;
  }

  @override
  Future<void> loadProfilePath(String path) async =>
      loadedProfilePaths.add(path);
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

  @override
  Future<String?> readProfilePath() async {
    _check();
    return super.readProfilePath();
  }

  @override
  Future<String?> readProfileYaml() async {
    _check();
    return super.readProfileYaml();
  }

  @override
  Future<void> loadProfileFromYaml(String yaml) async {
    _check();
    await super.loadProfileFromYaml(yaml);
  }

  @override
  Future<void> loadProfilePath(String path) async {
    _check();
    await super.loadProfilePath(path);
  }

  void reset() {
    mode = 0;
    current = ['xbox-elite', 'keyboard', 'mouse'];
    modes.clear();
    targets.clear();
    loadedProfileYamls.clear();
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
    expect(nav('ui_context'), NavKey.x);
    expect(nav('ui_action'), NavKey.y);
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
    // Profil patché appliqué au démarrage (conserve les mappings existants).
    expect(src.loadedProfileYamls, hasLength(1));
    expect(src.loadedProfileYamls.single, contains('button: LeftTop'));
    expect(src.loadedProfileYamls.single, contains('dbus: ui_quick'));
    expect(src.loadedProfileYamls.single, contains('dbus: ui_guide'));
    // Manette lisible sans Steam, posée une fois au démarrage.
    expect(src.targets, [
      ['xb360', 'keyboard', 'mouse'],
    ]);
    await svc.dispose();
    expect(
      src.loadedProfilePaths,
      ['/usr/share/inputplumber/profiles/default.yaml'],
    );
  });

  test('échec chargement profil : erreur signalée, démarrage non bloqué',
      () async {
    final src = FakeSource()..failLoadProfile = true;
    final svc = InputPlumberInputService(source: src);
    final errors = <String>[];
    svc.onError.listen((e) => errors.add(e.message));
    await svc.start([Binding.defaultGuide]);
    await pump();
    expect(errors, contains('InputPlumber: profile refused'));
    expect(src.modes, [InterceptMode.always]);
    expect(src.targets, [
      ['xb360', 'keyboard', 'mouse'],
    ]);
    await svc.dispose();
  });

  test('ui_quick D-Bus ouvre le menu rapide en modes always et pass', () async {
    final src = FakeSource();
    var now = Duration.zero;
    final svc = InputPlumberInputService(source: src, elapsed: () => now);
    final keys = <NavEvent>[];
    svc.onKey.listen(keys.add);
    await svc.start([Binding.defaultGuide]);

    now += const Duration(seconds: 1);
    src.controller
      ..add(const InputPlumberEvent('ui_quick', 1))
      ..add(const InputPlumberEvent('ui_quick', 0));
    await pump();

    await svc.setApplicationForeground(foreground: true);
    now += const Duration(seconds: 1);
    src.controller
      ..add(const InputPlumberEvent('ui_quick', 1))
      ..add(const InputPlumberEvent('ui_quick', 0));
    await pump();

    expect(keys.map((e) => (e.key, e.pressed)), [
      (NavKey.quickMenu, true),
      (NavKey.quickMenu, false),
      (NavKey.quickMenu, true),
      (NavKey.quickMenu, false),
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
    svc.onError.listen((e) => errors.add(e.message));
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

    // En jeu : l'appui vient du passif, le rebond du D-Bus.
    presses.clear();
    await svc.setApplicationForeground(foreground: true);
    now += const Duration(seconds: 1);
    passive.controller.add(const NavEvent(NavKey.volumeUp, pressed: true));
    await pumpEventQueue();
    now += const Duration(milliseconds: 15);
    passive.controller.add(const NavEvent(NavKey.volumeUp, pressed: false));
    await pumpEventQueue();
    await send('ui_volume_up', [10, 60]);
    expect(presses, [NavKey.volumeUp]);
    await svc.dispose();
  });

  test('touches passives : volume et alimentation transmis dans tous les modes',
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

    await press(NavKey.volumeUp);
    await press(NavKey.power);
    await svc.setApplicationForeground(foreground: true);
    await press(NavKey.volumeDown);
    await svc.acquireIsolation();
    await press(NavKey.volumeUp);
    expect(keys, [
      NavKey.volumeUp,
      NavKey.power,
      NavKey.volumeDown,
      NavKey.volumeUp,
    ]);

    await svc.dispose();
    expect(passive.closed, isTrue);
  });

  group('mode après un échec', () {
    late _ModeSource src;
    late FakeClock clock;
    late InputPlumberInputService svc;
    late List<String> errors;

    setUp(() async {
      src = _ModeSource();
      clock = FakeClock();
      svc = InputPlumberInputService(source: src, delayed: clock.call);
      errors = [];
      svc.onError.listen((e) => errors.add(e.message));
      await svc.start([]);
      await svc.setApplicationForeground(foreground: true);
      src.modes.clear();
    });

    tearDown(() => svc.dispose());

    /// Libère pendant que la bascule vers le jeu traîne : la libération
    /// expire avant d'avoir pu écrire.
    Future<InputIsolationResult> releaseDuringSlowSwitch() async {
      await svc.setApplicationForeground(foreground: false);
      final gate = src.gate = Completer<void>();
      final switching = svc.setApplicationForeground(foreground: true);
      await pump();
      final result = await svc.releaseIsolation(timeout: Duration.zero);
      gate.complete();
      await switching;
      await pump();
      return result;
    }

    test('libération échouée sans isolation : le jeu garde la manette',
        () async {
      final result = await releaseDuringSlowSwitch();
      expect(result.code, InputIsolationResultCode.timeout);
      expect(svc.isolationState, InputIsolationState.released);
      expect(src.mode, InterceptMode.pass);
    });

    test('libération échouée après une acquisition échouée', () async {
      src.failures = 1;
      await svc.acquireIsolation();
      await pump();
      final result = await releaseDuringSlowSwitch();
      expect(result.code, InputIsolationResultCode.timeout);
      expect(svc.isolationState, InputIsolationState.failed);
      expect(src.mode, InterceptMode.pass);
    });

    test('libération abandonnée pendant une acquisition : celle-ci aboutit',
        () async {
      final gate = src.gate = Completer<void>();
      final acquiring = svc.acquireIsolation();
      await pump();
      await svc.releaseIsolation(timeout: Duration.zero);
      expect(svc.isolationState, InputIsolationState.acquiring);
      gate.complete();
      expect((await acquiring).acquired, isTrue);
      await pump();
      expect(svc.isolationState, InputIsolationState.acquired);
      expect(src.mode, InterceptMode.always);
    });

    test('libération refusée après la fin de l\'acquisition en cours',
        () async {
      final gate = src.gate = Completer<void>();
      final acquiring = svc.acquireIsolation();
      await pump();
      final releasing = svc.releaseIsolation();
      src.failures = 2; // l'acquisition puis la libération
      gate.complete();
      await Future.wait([acquiring, releasing]);
      await pump();
      expect(svc.isolationState, InputIsolationState.failed);
      expect(src.mode, InterceptMode.pass);
    });

    test('deux libérations refusées : retour à l\'état acquis', () async {
      await svc.acquireIsolation();
      final gate = src.gate = Completer<void>();
      final first = svc.releaseIsolation();
      await pump();
      final second = svc.releaseIsolation();
      src.failures = 2;
      gate.complete();
      await Future.wait([first, second]);
      await pump();
      expect(svc.isolationState, InputIsolationState.acquired);
      expect(src.mode, InterceptMode.always);
    });

    test('acquisition échouée : le jeu retrouve la manette', () async {
      src.failures = 1;
      final result = await svc.acquireIsolation();
      expect(result.code, InputIsolationResultCode.failed);
      await pump();
      expect(src.modes, [InterceptMode.always, InterceptMode.pass]);
      expect(src.mode, InterceptMode.pass);
      expect(clock.pending, isEmpty);
    });

    test('libération échouée : l\'isolation reste effective', () async {
      final acquired = await svc.acquireIsolation();
      src.failures = 1;
      final result =
          await svc.releaseIsolation(generation: acquired.generation);
      expect(result.code, InputIsolationResultCode.failed);
      await pump();
      expect(src.mode, InterceptMode.always);
      expect(svc.isolationState, InputIsolationState.acquired);
    });

    test('écriture aboutie après l\'expiration : annulée ensuite', () async {
      final gate = src.gate = Completer<void>();
      final result = await svc.acquireIsolation(timeout: Duration.zero);
      expect(result.code, InputIsolationResultCode.timeout);
      // Le résultat n'a pas attendu la remise en ordre.
      expect(src.modes, isEmpty);
      gate.complete();
      await pump();
      expect(src.modes, [InterceptMode.always, InterceptMode.pass]);
      expect(src.mode, InterceptMode.pass);
    });

    test('remise en ordre refusée : essais espacés puis réussite', () async {
      src.failures = 3;
      await svc.acquireIsolation();
      await pump();
      expect(clock.pending.single.delay, svc.retryDelays[0]);
      await clock.next();
      expect(clock.pending.single.delay, svc.retryDelays[1]);
      await clock.next();
      expect(src.mode, InterceptMode.pass);
      expect(clock.pending, isEmpty);
      expect(errors, isEmpty);
    });

    test('toujours refusée : abandon avec une erreur', () async {
      src.failures = 100;
      await svc.acquireIsolation();
      await pump();
      await clock.drain();
      expect(clock.timers, hasLength(svc.retryDelays.length));
      expect(errors, ['InputPlumber: timeout']);
      src.failures = 0;
    });

    test('nouvelle demande pendant les essais : ils s\'arrêtent', () async {
      src.failures = 2;
      await svc.acquireIsolation();
      await pump();
      final timer = clock.pending.single;
      await svc.setApplicationForeground(foreground: false);
      src.modes.clear();
      timer.call();
      await pump();
      expect(src.modes, isEmpty);
      expect(src.mode, InterceptMode.always);
    });

    test('nouvelle demande refusée : les essais reprennent pour elle',
        () async {
      src.failures = 2;
      await svc.acquireIsolation();
      await pump();
      src.failures = 2;
      await svc.setApplicationForeground(foreground: false);
      await pump();
      await clock.next();
      expect(src.mode, InterceptMode.always);
    });

    test('coupure pendant les essais : la reprise du service s\'en charge',
        () async {
      src.failures = 2;
      await svc.acquireIsolation();
      await pump();
      final timer = clock.pending.single;
      src.links.add(InputPlumberLink.lost);
      await pump();
      expect(timer.cancelled, isTrue);
    });

    test('dispose pendant les essais : plus aucune écriture', () async {
      src.failures = 2;
      await svc.acquireIsolation();
      await pump();
      final timer = clock.pending.single;
      await svc.dispose();
      expect(timer.cancelled, isTrue);
      src.modes.clear();
      timer.call();
      await pump();
      expect(src.modes, isEmpty);
    });
  });

  test('premier mode refusé au démarrage : réessayé', () async {
    final src = _ModeSource()..failSet = true;
    final clock = FakeClock();
    final svc = InputPlumberInputService(source: src, delayed: clock.call);
    addTearDown(svc.dispose);
    await svc.start([]);
    await pump();
    expect(src.modes, isEmpty);
    src.failSet = false;
    await clock.next();
    expect(src.modes, [InterceptMode.always]);
  });

  group('profil envoyé pendant une coupure', () {
    late _SlowProfileSource src;
    late FakeClock clock;
    late InputPlumberInputService svc;

    setUp(() {
      src = _SlowProfileSource();
      clock = FakeClock();
      svc = InputPlumberInputService(source: src, delayed: clock.call);
    });

    tearDown(() => svc.dispose());

    Future<void> restart() async {
      src.links.add(InputPlumberLink.lost);
      await pump();
      src.reset();
      src.links.add(InputPlumberLink.returned);
      await pump();
    }

    test('au démarrage, succès tardif : la reprise recharge', () async {
      final gate = src.profileGate = Completer<void>();
      final started = svc.start([]);
      await pump();
      await restart();
      gate.complete();
      await started;
      await clock.drain();
      expect(src.loadedProfileYamls, hasLength(1));
    });

    test('réglage, succès tardif : la reprise recharge', () async {
      await svc.start([]);
      final gate = src.profileGate = Completer<void>();
      final update = svc.setPaddleMappings({'LeftPaddle1': 'South'});
      await pump();
      await restart();
      gate.complete();
      await update;
      await clock.drain();
      expect(src.loadedProfileYamls.single, contains('button: South'));
    });

    test('réglage, échec tardif : le profil reposé reste acquis', () async {
      await svc.start([]);
      final gate = src.profileGate = Completer<void>();
      final update = svc.setPaddleMappings({'LeftPaddle1': 'South'});
      final failed = expectLater(update, throwsA(isA<InputPlumberException>()));
      await pump();
      await restart();
      await clock.drain();
      gate.completeError(const InputPlumberException('NoReply'));
      await failed;
      await svc.setPaddleMappings({'LeftPaddle1': 'South'});
      expect(src.loadedProfileYamls, hasLength(1));
    });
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
      svc.onError.listen((e) => errors.add(e.message));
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
      expect(src.loadedProfileYamls, hasLength(1));
      expect(src.loadedProfileYamls.single, contains('dbus: ui_quick'));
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

    test('setTargetGamepad writes again after a failed switch', () async {
      src.targets.clear();
      src.failTargets = true;
      await expectLater(
        svc.setTargetGamepad('ds5'),
        throwsA(isA<InputPlumberException>()),
      );
      src.failTargets = false;
      await svc.setTargetGamepad('ds5');
      expect(src.targets, hasLength(2));
      await svc.setTargetGamepad('ds5');
      expect(src.targets, hasLength(2));
    });

    test('cible refusée au démarrage : la même demande l\'écrit', () async {
      final refusing = FakeSource()..failTargets = true;
      final other = InputPlumberInputService(source: refusing);
      addTearDown(other.dispose);
      await other.start([]);
      refusing.failTargets = false;
      await other.setTargetGamepad('xb360');
      expect(refusing.targets, hasLength(2));
    });

    test('cible trouvée en place à la reprise : pas réécrite', () async {
      await link(InputPlumberLink.lost);
      src.reset();
      src.current = ['xb360', 'keyboard', 'mouse'];
      await link(InputPlumberLink.returned);
      await clock.drain();
      await svc.setTargetGamepad('xb360');
      expect(src.targets, isEmpty);
    });

    test('cible déjà en place au démarrage (ordre différent) : pas réécrite',
        () async {
      final ready = FakeSource()..current = ['keyboard', 'xb360', 'mouse'];
      final other = InputPlumberInputService(source: ready);
      addTearDown(other.dispose);
      await other.start([]);
      expect(ready.targets, isEmpty);
      await other.setTargetGamepad('xb360');
      expect(ready.targets, isEmpty);
    });

    test('cible en trop ou dupliquée à la reprise : réécrite proprement',
        () async {
      await link(InputPlumberLink.lost);
      src.reset();
      src.current = ['xb360', 'xb360', 'keyboard', 'mouse'];
      await link(InputPlumberLink.returned);
      await clock.drain();
      expect(src.targets, [
        ['xb360', 'keyboard', 'mouse'],
      ]);
      expect(src.current, ['xb360', 'keyboard', 'mouse']);
    });

    test('setTargetGamepad switches target only on change and restores it',
        () async {
      src.targets.clear();
      expect(svc.currentTargetGamepad, 'xb360');
      await svc.setTargetGamepad('xb360');
      expect(src.targets, isEmpty);

      await svc.setTargetGamepad('ds5');
      expect(svc.currentTargetGamepad, 'ds5');
      expect(svc.targetDevices, ['ds5', 'keyboard', 'mouse']);
      expect(src.targets, [
        ['ds5', 'keyboard', 'mouse'],
      ]);

      await svc.setTargetGamepad('ds5');
      expect(src.targets, hasLength(1));

      // After restart with default xb360, restore re-applies ds5.
      await link(InputPlumberLink.lost);
      src.reset();
      src.current = ['xb360', 'keyboard', 'mouse'];
      await link(InputPlumberLink.returned);
      await clock.drain();
      expect(src.targets, [
        ['ds5', 'keyboard', 'mouse'],
      ]);
      expect(src.current, ['ds5', 'keyboard', 'mouse']);
    });

    test('setPaddleMappings caches base YAML across updates and restores',
        () async {
      src.loadedProfileYamls.clear();
      await svc.setPaddleMappings({'LeftPaddle1': 'South'});
      expect(src.loadedProfileYamls, hasLength(1));
      expect(src.loadedProfileYamls.last, contains('button: LeftTop'));
      expect(src.loadedProfileYamls.last, contains('button: South'));

      // Changing mapping drops LeftPaddle1->South and keeps original LeftTop.
      await svc.setPaddleMappings({'RightPaddle1': 'East'});
      expect(src.loadedProfileYamls, hasLength(2));
      expect(src.loadedProfileYamls.last, contains('button: LeftTop'));
      expect(src.loadedProfileYamls.last, isNot(contains('button: South')));
      expect(src.loadedProfileYamls.last, contains('button: East'));

      // Clearing mappings restores only base + Guide/QuickAccess.
      await svc.setPaddleMappings(const {});
      expect(src.loadedProfileYamls, hasLength(3));
      expect(src.loadedProfileYamls.last, contains('button: LeftTop'));
      expect(src.loadedProfileYamls.last, isNot(contains('button: East')));
    });

    test('setGyroFallback caches base YAML, preserves paddles, and clears',
        () async {
      src.loadedProfileYamls.clear();
      await svc.setPaddleMappings({'LeftPaddle1': 'South'});
      await svc.setGyroFallback(
        const InputPlumberGyroFallback(
          mode: 'mouse',
          sensitivity: 1.5,
          invertY: true,
        ),
      );
      expect(src.loadedProfileYamls, hasLength(2));
      expect(src.loadedProfileYamls.last, contains('button: South'));
      expect(
        src.loadedProfileYamls.last,
        contains('Gyro Fallback (Mouse)'),
      );
      expect(src.loadedProfileYamls.last, contains('name: Gyro1'));
      expect(src.loadedProfileYamls.last, contains('speed_pps: 1200'));

      // Clearing gyro keeps paddle mapping.
      await svc.setGyroFallback(null);
      expect(src.loadedProfileYamls, hasLength(3));
      expect(src.loadedProfileYamls.last, contains('button: South'));
      expect(src.loadedProfileYamls.last, isNot(contains('Gyro Fallback')));

      // Re-applying identical paddle or gyro values skips redundant D-Bus YAML
      // reloads.
      await svc.setPaddleMappings({'LeftPaddle1': 'South'});
      await svc.setGyroFallback(null);
      expect(src.loadedProfileYamls, hasLength(3));
    });

    test('setKeyboardNav caches base YAML, preserves paddles/gyro, and clears',
        () async {
      src.loadedProfileYamls.clear();
      await svc.setPaddleMappings({'LeftPaddle1': 'North'});
      await svc.setKeyboardNav(true);
      expect(src.loadedProfileYamls, hasLength(2));
      expect(src.loadedProfileYamls.last, contains('button: North'));
      expect(
        src.loadedProfileYamls.last,
        contains('$keyboardNavEntryPrefix DPadUp'),
      );
      expect(src.loadedProfileYamls.last, contains('- keyboard: KeyEnter'));
      expect(src.loadedProfileYamls.last, contains('- dbus: ui_guide'));
      expect(src.loadedProfileYamls.last, contains('- dbus: ui_quick'));

      // Re-applying identical value skips redundant reload.
      await svc.setKeyboardNav(true);
      expect(src.loadedProfileYamls, hasLength(2));

      // Disabling removes Keyboard Nav entries while keeping paddles.
      await svc.setKeyboardNav(false);
      expect(src.loadedProfileYamls, hasLength(3));
      expect(src.loadedProfileYamls.last, contains('button: North'));
      expect(
        src.loadedProfileYamls.last,
        isNot(contains(keyboardNavEntryPrefix)),
      );
    });

    test('updating profile in pass mode re-applies SetInterceptActivation',
        () async {
      await svc.setApplicationForeground(foreground: true);
      src.activations.clear();
      src.modes.clear();

      await svc.setKeyboardNav(true);
      expect(src.activations, hasLength(1));
      expect(src.modes, isEmpty);

      await svc.setPaddleMappings({'LeftPaddle1': 'South'});
      expect(src.activations, hasLength(2));
      expect(src.modes, isEmpty);
    });

    test(
      'setInterceptActivation is only sent once per profile/epoch and '
      'superseded mode requests are coalesced',
      () async {
        src.activations.clear();
        src.modes.clear();
        await svc.setApplicationForeground(foreground: true);
        expect(src.activations, hasLength(1));

        // Opening and closing an overlay reuses the already-set activation.
        final acq = await svc.acquireIsolation();
        expect(acq.acquired, isTrue);
        final rel = await svc.releaseIsolation(generation: acq.generation);
        expect(rel.released, isTrue);
        expect(src.activations, hasLength(1));

        // Superseded mode transitions in the queue are skipped so the latest
        // acquireIsolation is not delayed behind obsolete calls.
        final gate = Completer<void>();
        final slowSource = _GatedModeSource(gate);
        final slowSvc = InputPlumberInputService(source: slowSource);
        await slowSvc.start(const []);
        slowSource.modes.clear();
        slowSource.blockNextSetMode = true;

        final fgFuture = slowSvc.setApplicationForeground(foreground: true);
        final acqFuture = slowSvc.acquireIsolation();
        gate.complete();
        await fgFuture;
        final res = await acqFuture;
        expect(res.acquired, isTrue);
        // La bascule en `pass`, dépassée, n'est jamais écrite.
        expect(slowSource.modes, isEmpty);
        await slowSvc.dispose();
      },
    );
  });

  group('reset()', () {
    test(
      'refreshes composite device and reapplies targets, profile and mode '
      'without duplicating subscriptions',
      () async {
        final src = FakeSource();
        final svc = InputPlumberInputService(source: src);
        addTearDown(svc.dispose);

        // Safe no-op before start.
        await svc.reset();
        expect(src.refreshes, 0);

        await svc.start([Binding.defaultGuide]);
        await svc.setTargetGamepad('ds5');
        await svc.setPaddleMappings({'LeftPaddle1': 'South'});
        await svc.setApplicationForeground(foreground: true);

        final keys = <NavEvent>[];
        svc.onKey.listen(keys.add);
        // Simulate a stuck held key before reset.
        src.controller.add(const InputPlumberEvent('ui_down', 1));
        await pump();

        src.targets.clear();
        src.loadedProfileYamls.clear();
        src.modes.clear();
        src.activations.clear();

        // Repeated sequential resets remain idempotent and never duplicate
        // event subscriptions.
        await svc.reset();
        await svc.reset();

        expect(src.refreshes, 2);
        expect(src.targets, [
          ['ds5', 'keyboard', 'mouse'],
          ['ds5', 'keyboard', 'mouse'],
        ]);
        expect(src.loadedProfileYamls, hasLength(2));
        expect(src.loadedProfileYamls.last, contains('button: South'));
        expect(src.activations, hasLength(2));
        expect(src.modes, [InterceptMode.pass, InterceptMode.pass]);

        // Held key was released once on the first reset.
        expect(keys.map((e) => (e.key, e.pressed)), [
          (NavKey.down, true),
          (NavKey.down, false),
        ]);

        // Subsequent events arrive exactly once (no duplicate D-Bus listener).
        keys.clear();
        src.controller
          ..add(const InputPlumberEvent('ui_accept', 1))
          ..add(const InputPlumberEvent('ui_accept', 0));
        await pump();
        expect(keys.map((e) => (e.key, e.pressed)), [
          (NavKey.a, true),
          (NavKey.a, false),
        ]);

        // Safe no-op after dispose.
        await svc.dispose();
        await svc.reset();
        expect(src.refreshes, 2);
      },
    );

    test('coalesces concurrent reset calls and propagates failures', () async {
      final gate = Completer<void>();
      final src = _SlowRefreshSource(gate);
      final svc = InputPlumberInputService(source: src);
      addTearDown(svc.dispose);
      await svc.start([]);

      src.targets.clear();
      src.modes.clear();

      final first = svc.reset();
      final second = svc.reset();
      gate.complete();
      await Future.wait([first, second]);

      expect(src.refreshes, 1);
      expect(src.targets, hasLength(1));
      expect(src.modes, [InterceptMode.always]);

      // D-Bus error during reset surfaces to caller and error stream.
      final errors = <String>[];
      svc.onError.listen((e) => errors.add(e.message));
      src.failTargets = true;
      await expectLater(svc.reset(), throwsA(isA<InputPlumberException>()));
      await pump();
      expect(errors, isNotEmpty);
    });
  });
}

class _SlowRefreshSource extends FakeSource {
  _SlowRefreshSource(this.gate);

  final Completer<void> gate;
  bool _gated = true;

  @override
  Future<void> refresh() async {
    if (_gated) {
      _gated = false;
      await gate.future;
    }
    await super.refresh();
  }
}

class _GatedModeSource extends FakeSource {
  _GatedModeSource(this.gate);

  final Completer<void> gate;
  bool blockNextSetMode = false;

  @override
  Future<void> setInterceptMode(int mode) async {
    if (blockNextSetMode) {
      blockNextSetMode = false;
      await gate.future;
    }
    await super.setInterceptMode(mode);
  }
}

/// L'appel expire côté client, mais le service applique quand même le mode.
class _ModeSource extends FakeSource {
  int mode = InterceptMode.pass;
  int failures = 0;

  /// Retient la prochaine écriture.
  Completer<void>? gate;

  @override
  Future<void> setInterceptMode(int value) async {
    final held = gate;
    gate = null;
    await held?.future;
    await super.setInterceptMode(value);
    mode = value;
    if (failures > 0) {
      failures--;
      throw const InputPlumberException('timeout');
    }
  }
}

/// Un envoi de profil retenu, parti vers le service d'avant la coupure.
class _SlowProfileSource extends RestartSource {
  Completer<void>? profileGate;

  @override
  Future<void> loadProfileFromYaml(String yaml) async {
    final held = profileGate;
    if (held == null) return super.loadProfileFromYaml(yaml);
    profileGate = null;
    await held.future;
  }
}
