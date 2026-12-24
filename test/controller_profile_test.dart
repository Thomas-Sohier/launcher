import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_inputplumber/launcher_input_inputplumber.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_store.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

class _FakeInputPlumberSource implements InputPlumberSource {
  final eventsController = StreamController<InputPlumberEvent>.broadcast();
  final linkController = StreamController<InputPlumberLink>.broadcast();
  final targets = <List<String>>[];
  final loadedYamls = <String>[];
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

  @override
  Future<String?> deviceName() async => 'Legion Go';

  @override
  Future<int> readInterceptMode() async => InterceptMode.always;

  @override
  Future<void> setInterceptMode(int mode) async {}

  @override
  Future<void> setInterceptActivation(InterceptActivation activation) async {}

  @override
  Future<void> setTargetDevices(List<String> types) async => targets.add(types);

  @override
  Future<List<String>?> readTargetDevices() async =>
      targets.isEmpty ? null : targets.last;

  @override
  Future<String?> readProfilePath() async => null;

  @override
  Future<String?> readProfileYaml() async => profileYaml;

  @override
  Future<void> loadProfileFromYaml(String yaml) async {
    loadedYamls.add(yaml);
    profileYaml = yaml;
  }

  @override
  Future<void> loadProfilePath(String path) async {}

  @override
  Future<void> refresh() async {}

  @override
  Stream<InputPlumberEvent> get events => eventsController.stream;

  @override
  Stream<InputPlumberLink> get link => linkController.stream;

  @override
  Future<void> close() async {
    await eventsController.close();
    await linkController.close();
  }
}

class _FakeControllerProfilePort implements ControllerProfilePort {
  final targets = <GamepadTarget>[];
  final paddles = <Map<String, String>>[];
  final gyros = <GyroConfig>[];

  @override
  bool get isSupported => true;

  @override
  Future<void> setTargetGamepad(GamepadTarget target) async {
    targets.add(target);
  }

  @override
  Future<void> setPaddleMappings(Map<String, String> mappings) async {
    paddles.add(mappings);
  }

  @override
  Future<void> setGyroConfig(GyroConfig config) async {
    gyros.add(config);
  }
}

/// Une écriture ne prend effet qu'à sa résolution, comme sur le bus.
class _GatedPort implements ControllerProfilePort {
  final sent = <GamepadTarget>[];
  final gates = <Completer<void>>[];
  GamepadTarget? current;

  @override
  bool get isSupported => true;

  @override
  Future<void> setTargetGamepad(GamepadTarget target) async {
    sent.add(target);
    final gate = Completer<void>();
    gates.add(gate);
    await gate.future;
    current = target;
  }

  @override
  Future<void> setPaddleMappings(Map<String, String> mappings) async {}

  @override
  Future<void> setGyroConfig(GyroConfig config) async {}
}

/// Applique la valeur puis échoue, comme un appel expiré côté client.
class _TimingOutPort extends _FakeControllerProfilePort {
  bool timingOut = false;

  void _expire() {
    if (timingOut) throw TimeoutException('bus');
  }

  @override
  Future<void> setTargetGamepad(GamepadTarget target) async {
    await super.setTargetGamepad(target);
    _expire();
  }

  @override
  Future<void> setPaddleMappings(Map<String, String> mappings) async {
    await super.setPaddleMappings(mappings);
    _expire();
  }

  @override
  Future<void> setGyroConfig(GyroConfig config) async {
    await super.setGyroConfig(config);
    _expire();
  }
}

ProviderContainer _container(
  ControllerProfilePort port,
  ControllerProfiles profiles,
) {
  final container = ProviderContainer(
    overrides: [
      controllerProfilePortProvider.overrideWithValue(port),
      controllerProfileStoreProvider.overrideWithValue(
        MemoryControllerProfileStore(profiles),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

class _TargetSettings extends Notifier<Settings> {
  @override
  Settings build() => const Settings();

  void setTarget(GamepadTarget target) {
    state = state.copyWith(targetGamepad: target);
  }
}

final _targetSettingsProvider = NotifierProvider<_TargetSettings, Settings>(
  _TargetSettings.new,
);

void main() {
  test(
    'controllerProfilePortProvider falls back to unsupported for ManualInputService',
    () {
      final container = ProviderContainer(
        overrides: [
          inputServiceProvider.overrideWithValue(ManualInputService()),
        ],
      );
      addTearDown(container.dispose);

      final port = container.read(controllerProfilePortProvider);
      expect(port, isA<UnsupportedControllerProfile>());
      expect(port.isSupported, isFalse);
    },
  );

  test(
    'controllerProfilePortProvider adapts InputPlumberInputService inside HybridInputService',
    () async {
      final source = _FakeInputPlumberSource();
      final primary = InputPlumberInputService(source: source);
      await primary.start(const []);
      final hybrid = HybridInputService(
        primary: primary,
        secondary: ManualInputService(),
      );
      final container = ProviderContainer(
        overrides: [inputServiceProvider.overrideWithValue(hybrid)],
      );
      addTearDown(() async {
        container.dispose();
        await hybrid.dispose();
      });

      final port = container.read(controllerProfilePortProvider);
      expect(port.isSupported, isTrue);

      await port.setTargetGamepad(GamepadTarget.ds5);
      expect(source.targets.last, ['ds5', 'keyboard', 'mouse']);

      await port.setPaddleMappings({'LeftPaddle1': 'South'});
      expect(source.loadedYamls.last, contains('button: LeftPaddle1'));
      expect(source.loadedYamls.last, contains('button: South'));

      await port.setGyroConfig(
        const GyroConfig(
          mode: GyroMode.asMouse,
          activation: GyroActivation.holdL1,
          sensitivityPercent: 125,
          invertY: true,
        ),
      );
      expect(source.loadedYamls.last, contains('Gyro Fallback (Mouse)'));
      expect(source.loadedYamls.last, contains('speed_pps: 1000'));
      // InputPlumber's DeviceProfile v1 schema has no such keys and rejects
      // unknown ones (BUGS.md).
      expect(source.loadedYamls.last, isNot(contains('activation:')));
      expect(source.loadedYamls.last, isNot(contains('invert_y:')));

      await port.setGyroConfig(const GyroConfig(mode: GyroMode.native));
      expect(source.loadedYamls.last, isNot(contains('Gyro Fallback')));
    },
  );

  test(
    'controllerProfileSyncProvider pushes targetGamepad setting changes',
    () async {
      final fakePort = _FakeControllerProfilePort();
      final container = ProviderContainer(
        overrides: [
          controllerProfilePortProvider.overrideWithValue(fakePort),
          settingsProvider.overrideWith(
            (ref) => ref.watch(_targetSettingsProvider),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.listen(controllerProfileSyncProvider, (_, __) {});
      await pumpEventQueue();
      expect(fakePort.targets, [GamepadTarget.xb360]);

      container
          .read(_targetSettingsProvider.notifier)
          .setTarget(GamepadTarget.ds5);
      await pumpEventQueue();
      expect(fakePort.targets, [GamepadTarget.xb360, GamepadTarget.ds5]);
    },
  );

  test(
    'controllerProfilesProvider loads from store and persists mutations',
    () async {
      final store = MemoryControllerProfileStore(
        ControllerProfiles(
          global: ControllerProfile(
            paddleMappings: const {'LeftPaddle1': 'L3'},
          ),
        ),
      );
      final container = ProviderContainer(
        overrides: [controllerProfileStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      final loaded = await container
          .read(controllerProfilesProvider.notifier)
          .loaded();
      expect(loaded.global.paddleMappings, {'LeftPaddle1': 'L3'});

      final notifier = container.read(controllerProfilesProvider.notifier);
      await notifier.setGlobalTarget(GamepadTarget.ds5);
      await notifier.setAppTarget('game:a', GamepadTarget.xb360);
      await notifier.setAppPaddle('game:a', 'RightPaddle1', 'R3');
      await notifier.setGlobalPaddle('LeftPaddle1', null);

      expect(store.profiles.global.targetGamepad, GamepadTarget.ds5);
      expect(store.profiles.global.paddleMappings, isEmpty);
      expect(
        store.profiles.forApp('game:a').targetGamepad,
        GamepadTarget.xb360,
      );
      expect(store.profiles.forApp('game:a').paddleMappings, {
        'RightPaddle1': 'R3',
      });

      await notifier.resetApp('game:a');
      expect(store.profiles.apps, isEmpty);
    },
  );

  test(
    'controllerProfileApplier applies per-game overrides, pauses sync, and restores global',
    () async {
      final fakePort = _FakeControllerProfilePort();
      final store = MemoryControllerProfileStore(
        ControllerProfiles(
          global: ControllerProfile(
            paddleMappings: const {'LeftPaddle1': 'L3', 'RightPaddle1': 'R3'},
          ),
          apps: {
            'game:ds5': ControllerProfile(
              targetGamepad: GamepadTarget.ds5,
              paddleMappings: const {'LeftPaddle1': 'A'},
            ),
          },
        ),
      );
      final container = ProviderContainer(
        overrides: [
          controllerProfilePortProvider.overrideWithValue(fakePort),
          controllerProfileStoreProvider.overrideWithValue(store),
          settingsProvider.overrideWith(
            (ref) => ref.watch(_targetSettingsProvider),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.listen(controllerProfileSyncProvider, (_, __) {});
      await pumpEventQueue();
      expect(fakePort.targets, [GamepadTarget.xb360]);

      final applier = container.read(controllerProfileApplierProvider);
      await applier.apply('game:ds5');
      expect(applier.activeAppId, 'game:ds5');
      expect(fakePort.targets.last, GamepadTarget.ds5);
      expect(fakePort.paddles.last, {'LeftPaddle1': 'A', 'RightPaddle1': 'R3'});

      // Changing settings target while a game is active should not fight it.
      final targetsBeforeSettingChange = fakePort.targets.length;
      container
          .read(_targetSettingsProvider.notifier)
          .setTarget(GamepadTarget.xb360);
      await pumpEventQueue();
      expect(fakePort.targets.length, targetsBeforeSettingChange);

      await applier.restoreHome();
      expect(applier.activeAppId, isNull);
      expect(fakePort.targets.last, GamepadTarget.xb360);
      expect(fakePort.paddles.last, {
        'LeftPaddle1': 'L3',
        'RightPaddle1': 'R3',
      });
    },
  );

  test(
    'GyroConfig JSON round-trip, clamping, and ControllerProfile inheritance',
    () {
      const config = GyroConfig(
        mode: GyroMode.asRightStick,
        activation: GyroActivation.holdPaddle,
        sensitivityPercent: 150,
        invertY: true,
      );
      expect(GyroConfig.fromJson(config.toJson()), config);

      final clamped = GyroConfig.fromJson(const {
        'mode': 'asMouse',
        'activation': 'toggle',
        'sensitivityPercent': 999,
        'invertY': true,
      });
      expect(clamped.mode, GyroMode.asMouse);
      expect(clamped.activation, GyroActivation.toggle);
      expect(clamped.sensitivityPercent, GyroConfig.maxSensitivity);
      expect(clamped.invertY, isTrue);

      final global = ControllerProfile(gyro: config);
      final inherited = ControllerProfile.empty.over(global);
      expect(inherited.gyro, config);

      final overridden = ControllerProfile(gyro: GyroConfig.off).over(global);
      expect(overridden.gyro, GyroConfig.off);

      expect(ControllerProfile.fromJson(global.toJson()), global);
    },
  );

  test('controllerProfileApplier applies and restores gyro config', () async {
    final fakePort = _FakeControllerProfilePort();
    const globalGyro = GyroConfig(
      mode: GyroMode.asRightStick,
      activation: GyroActivation.always,
      sensitivityPercent: 75,
    );
    const gameGyro = GyroConfig(
      mode: GyroMode.asMouse,
      sensitivityPercent: 125,
      invertY: true,
    );
    final store = MemoryControllerProfileStore(
      ControllerProfiles(
        global: ControllerProfile(gyro: globalGyro),
        apps: {'game:fps': ControllerProfile(gyro: gameGyro)},
      ),
    );
    final container = ProviderContainer(
      overrides: [
        controllerProfilePortProvider.overrideWithValue(fakePort),
        controllerProfileStoreProvider.overrideWithValue(store),
        settingsProvider.overrideWith(
          (ref) => ref.watch(_targetSettingsProvider),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.listen(controllerProfileSyncProvider, (_, __) {});
    await pumpEventQueue();
    expect(fakePort.gyros.last, globalGyro);

    final applier = container.read(controllerProfileApplierProvider);
    await applier.apply('game:fps');
    expect(fakePort.gyros.last, gameGyro);

    await applier.restoreHome();
    expect(fakePort.gyros.last, globalGyro);
  });

  test('a game profile is written again after home changed the pad', () async {
    const gyro = GyroConfig(mode: GyroMode.asMouse);
    const homeGyro = GyroConfig(mode: GyroMode.asRightStick);
    final port = _FakeControllerProfilePort();
    final container = _container(
      port,
      ControllerProfiles(
        apps: {
          'game:x': ControllerProfile(
            targetGamepad: GamepadTarget.xb360,
            gyro: gyro,
          ),
        },
      ),
    );
    container.listen(controllerProfileSyncProvider, (_, _) {});
    final applier = container.read(controllerProfileApplierProvider);
    await applier.apply('game:x');
    await applier.restoreHome();

    final profiles = container.read(controllerProfilesProvider.notifier);
    await profiles.setGlobalTarget(GamepadTarget.ds5);
    await profiles.setGlobalGyro(homeGyro);
    await pumpEventQueue();
    expect(port.targets.last, GamepadTarget.ds5);
    expect(port.gyros.last, homeGyro);

    await applier.apply('game:x');
    expect(port.targets.last, GamepadTarget.xb360);
    expect(port.gyros.last, gyro);
  });

  test('a slow home write never lands after the game one', () async {
    final port = _GatedPort();
    final container = _container(
      port,
      ControllerProfiles(
        apps: {'game:x': ControllerProfile(targetGamepad: GamepadTarget.ds5)},
      ),
    );
    final applier = container.read(controllerProfileApplierProvider);

    unawaited(applier.restoreHome());
    await pumpEventQueue();
    unawaited(applier.apply('game:x'));
    await pumpEventQueue();
    expect(port.sent, [GamepadTarget.xb360]);

    // Résolues dans l'ordre inverse de l'envoi : le pire cas.
    while (port.gates.any((g) => !g.isCompleted)) {
      port.gates.lastWhere((g) => !g.isCompleted).complete();
      await pumpEventQueue();
    }
    expect(port.current, GamepadTarget.ds5);
  });

  test('a failed write leaves the value unknown', () async {
    const gyro = GyroConfig(mode: GyroMode.asMouse);
    final port = _TimingOutPort();
    final container = _container(
      port,
      ControllerProfiles(
        apps: {
          'game:x': ControllerProfile(
            targetGamepad: GamepadTarget.ds5,
            paddleMappings: const {'LeftPaddle1': 'A'},
            gyro: gyro,
          ),
        },
      ),
    );
    final applier = container.read(controllerProfileApplierProvider);
    await applier.restoreHome();

    port.timingOut = true;
    await applier.apply('game:x');
    port.timingOut = false;
    await applier.restoreHome();

    expect(port.targets, [
      GamepadTarget.xb360,
      GamepadTarget.ds5,
      GamepadTarget.xb360,
    ]);
    expect(port.paddles, [
      isEmpty,
      {'LeftPaddle1': 'A'},
      isEmpty,
    ]);
    expect(port.gyros, [GyroConfig.off, gyro, GyroConfig.off]);
  });
}
