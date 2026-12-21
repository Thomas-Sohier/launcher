import 'dart:async';

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_inputplumber/launcher_input_inputplumber.dart';
import 'package:test/test.dart';

class FakeSource implements InputPlumberSource {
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
}

class FakePassive implements PassiveKeySource {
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

    await svc.setApplicationForeground(true);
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

    await svc.setApplicationForeground(false);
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

  test('touches passives : volume toujours, bouton droit seulement en jeu',
      () async {
    final src = FakeSource();
    final passive = FakePassive();
    final svc = InputPlumberInputService(source: src, passiveKeys: passive);
    await svc.start([Binding.defaultGuide]);
    final keys = <NavKey>[];
    svc.onKey.listen((e) => keys.add(e.key));
    Future<void> press(NavKey k) async {
      passive.controller.add(NavEvent(k, true));
      await Future<void>.delayed(Duration.zero);
    }

    // Launcher au premier plan : le Guide de la manette virtuelle n'est pas
    // le bouton droit (InputPlumber l'envoie déjà par D-Bus).
    await press(NavKey.quickMenu);
    await press(NavKey.volumeUp);
    expect(keys, [NavKey.volumeUp]);

    await svc.setApplicationForeground(true);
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
}
