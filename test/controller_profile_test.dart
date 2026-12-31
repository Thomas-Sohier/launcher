import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_inputplumber/launcher_input_inputplumber.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_editor.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_store.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/machine_capabilities.dart';
import 'package:switch_launcher/src/features/settings/models/settings_schema.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_page.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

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
  final keyboardNavs = <bool>[];

  @override
  bool get isSupported => true;

  @override
  GyroFallbackCapabilities get gyroCapabilities =>
      const GyroFallbackCapabilities();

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

  @override
  Future<void> setKeyboardNav(bool enabled) async {
    keyboardNavs.add(enabled);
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
  GyroFallbackCapabilities get gyroCapabilities =>
      const GyroFallbackCapabilities();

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

  @override
  Future<void> setKeyboardNav(bool enabled) async {}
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

  @override
  Future<void> setKeyboardNav(bool enabled) async {
    await super.setKeyboardNav(enabled);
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
      expect(port.gyroCapabilities, const GyroFallbackCapabilities());
      expect(port.gyroCapabilities.supportsActivation, isTrue);
      expect(port.gyroCapabilities.supportsInvertY, isTrue);
      expect(port.gyroCapabilities.supportsStickSensitivity, isTrue);
    },
  );

  test('GyroFallbackCapabilities value equality and hashCode', () {
    const full = GyroFallbackCapabilities();
    const limited = GyroFallbackCapabilities(
      supportsActivation: false,
      supportsInvertY: false,
      supportsStickSensitivity: false,
    );
    const sameLimited = GyroFallbackCapabilities(
      supportsActivation: false,
      supportsInvertY: false,
      supportsStickSensitivity: false,
    );
    expect(limited, sameLimited);
    expect(limited.hashCode, sameLimited.hashCode);
    expect(limited, isNot(full));
  });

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
      expect(
        port.gyroCapabilities,
        const GyroFallbackCapabilities(
          supportsActivation: false,
          supportsInvertY: false,
          supportsStickSensitivity: false,
        ),
      );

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

      await port.setKeyboardNav(true);
      expect(
        source.loadedYamls.last,
        contains('$keyboardNavEntryPrefix DPadUp'),
      );
      expect(source.loadedYamls.last, contains('- keyboard: KeyEnter'));

      await port.setKeyboardNav(false);
      expect(source.loadedYamls.last, isNot(contains(keyboardNavEntryPrefix)));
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

  test('store write failures surface a localized error toast', () async {
    final container = ProviderContainer(
      overrides: [
        controllerProfileStoreProvider.overrideWithValue(_FailingStore()),
      ],
    );
    addTearDown(container.dispose);

    final toasts = <Toast>[];
    container.listen(toastProvider, (_, next) {
      if (next != null) toasts.add(next);
    });

    final saved = await container
        .read(controllerProfilesProvider.notifier)
        .setGlobalTarget(GamepadTarget.ds5);

    expect(saved, isFalse);
    expect(toasts, hasLength(1));
    expect(toasts.single.isError, isTrue);
    expect(toasts.single.message, contains('Could not save controller'));
    expect(toasts.single.message, contains('disk full'));
  });

  test('hardware apply failures surface a localized error toast', () async {
    final port = _TimingOutPort()..timingOut = true;
    final container = ProviderContainer(
      overrides: [
        controllerProfilePortProvider.overrideWithValue(port),
        controllerProfileStoreProvider.overrideWithValue(
          MemoryControllerProfileStore(
            ControllerProfiles(
              global: ControllerProfile(
                targetGamepad: GamepadTarget.ds5,
                paddleMappings: const {'LeftPaddle1': 'A'},
                gyro: const GyroConfig(mode: GyroMode.asMouse),
              ),
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final toasts = <Toast>[];
    container.listen(toastProvider, (_, next) {
      if (next != null) toasts.add(next);
    });

    await container.read(controllerProfileApplierProvider).restoreHome();

    expect(toasts, hasLength(4));
    expect(toasts.every((t) => t.isError), isTrue);
    expect(toasts[0].message, contains('Could not switch virtual controller'));
    expect(toasts[1].message, contains('Could not apply back-paddle mappings'));
    expect(toasts[2].message, contains('Could not apply gyro settings'));
    expect(toasts[3].message, contains('Could not apply keyboard navigation'));
  });

  test(
    'Settings Virtual controller edit updates global controller profile',
    () async {
      final store = MemoryControllerProfileStore();
      final config = _RecordingConfig();
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(() => config),
          controllerProfileStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(container.dispose);

      await container.read(configProvider.future);
      await container.read(controllerProfilesProvider.notifier).loaded();

      final row = kSettingsSchema
          .firstWhere((c) => c.title == 'Controllers')
          .rows
          .firstWhere((r) => r.label == 'Virtual controller');
      await container
          .read(settingsActionsProvider)
          .saveEdit(row, GamepadTarget.ds5.index);

      expect(store.profiles.global.targetGamepad, GamepadTarget.ds5);
      expect(
        container.read(controllerProfilesProvider).global.targetGamepad,
        GamepadTarget.ds5,
      );
      // config.toml is left as it was.
      expect(config.saved, isEmpty);
    },
  );

  test('config.toml gives the default until the profiles hold one', () async {
    final store = MemoryControllerProfileStore();
    final config = _RecordingConfig(
      const Settings(targetGamepad: GamepadTarget.ds5),
    );
    final port = _FakeControllerProfilePort();
    final container = ProviderContainer(
      overrides: [
        configProvider.overrideWith(() => config),
        controllerProfileStoreProvider.overrideWithValue(store),
        controllerProfilePortProvider.overrideWithValue(port),
      ],
    );
    addTearDown(container.dispose);
    await container.read(configProvider.future);
    await container.read(controllerProfilesProvider.notifier).loaded();
    expect(container.read(globalTargetGamepadProvider), GamepadTarget.ds5);

    final row = kSettingsSchema
        .expand((category) => category.rows)
        .firstWhere((row) => row.id == SettingsRowId.virtualController);
    // Already in use: nothing to write anywhere.
    await container
        .read(settingsActionsProvider)
        .saveEdit(row, GamepadTarget.ds5.index);
    expect(store.profiles.global.targetGamepad, isNull);

    await container
        .read(settingsActionsProvider)
        .saveEdit(row, GamepadTarget.xb360.index);
    expect(store.profiles.global.targetGamepad, GamepadTarget.xb360);
    expect(container.read(globalTargetGamepadProvider), GamepadTarget.xb360);
    expect(config.saved, isEmpty);
    expect(container.read(settingsProvider).targetGamepad, GamepadTarget.ds5);
  });

  test('a refused target of a game goes back too', () async {
    final store = MemoryControllerProfileStore();
    final port = _TimingOutPort()..timingOut = true;
    final container = _container(port, ControllerProfiles.empty);
    final applier = container.read(controllerProfileApplierProvider);
    port.timingOut = false;
    await applier.apply('game:a');
    port.timingOut = true;
    expect(
      await container
          .read(controllerProfileEditorProvider)
          .setTarget('game:a', GamepadTarget.ds5),
      isFalse,
    );
    expect(
      container.read(controllerProfilesProvider).forApp('game:a').targetGamepad,
      isNull,
    );
    expect(store.profiles.forApp('game:a').targetGamepad, isNull);
  });

  group('a refused virtual controller goes back', () {
    final row = kSettingsSchema
        .firstWhere((c) => c.title == 'Controllers')
        .rows
        .firstWhere((r) => r.label == 'Virtual controller');

    Future<(ProviderContainer, _RecordingConfig, List<Toast>)> choose({
      ControllerProfilePort? port,
      ControllerProfileStore? store,
    }) async {
      final config = _RecordingConfig();
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(() => config),
          controllerProfileStoreProvider.overrideWithValue(
            store ?? MemoryControllerProfileStore(),
          ),
          controllerProfilePortProvider.overrideWithValue(
            port ?? _FakeControllerProfilePort(),
          ),
        ],
      );
      addTearDown(container.dispose);
      final toasts = <Toast>[];
      container.listen(toastProvider, (_, next) {
        if (next != null) toasts.add(next);
      });
      await container.read(configProvider.future);
      await container.read(controllerProfilesProvider.notifier).loaded();
      await container
          .read(settingsActionsProvider)
          .saveEdit(row, GamepadTarget.ds5.index);
      return (container, config, toasts);
    }

    test('by the controller', () async {
      final store = MemoryControllerProfileStore();
      final (container, config, toasts) = await choose(
        port: _TimingOutPort()..timingOut = true,
        store: store,
      );
      expect(container.read(globalTargetGamepadProvider), GamepadTarget.xb360);
      expect(store.profiles.global.targetGamepad, isNull);
      expect(config.saved, isEmpty);
      expect(toasts, isNotEmpty);
      expect(toasts.every((t) => t.isError), isTrue);
    });

    test('by the file', () async {
      final (container, config, toasts) = await choose(store: _FailingStore());
      expect(container.read(globalTargetGamepadProvider), GamepadTarget.xb360);
      expect(config.saved, isEmpty);
      expect(toasts.single.isError, isTrue);
    });
  });

  testWidgets(
    'GameConfig (Global) and Settings Virtual controller stay in sync both ways',
    (tester) async {
      final store = MemoryControllerProfileStore();
      final config = _RecordingConfig();
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(() => config),
          controllerProfileStoreProvider.overrideWithValue(store),
          controllerProfilePortProvider.overrideWithValue(
            _FakeControllerProfilePort(),
          ),
          machineCapabilitiesProvider.overrideWithValue(
            const MachineCapabilities(hasControllerProfile: true),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(configProvider.future);
      await container.read(controllerProfilesProvider.notifier).loaded();

      final controllersCatIndex = kSettingsSchema.indexWhere(
        (c) => c.title == 'Controllers',
      );
      final virtualRowIndex = kSettingsSchema[controllersCatIndex].rows
          .indexWhere((r) => r.label == 'Virtual controller');
      container.read(shellControllerProvider.notifier).openSettings();
      final nav = container.read(settingsNavProvider.notifier);
      nav.selectCategory(controllersCatIndex);
      nav.intoContent();
      nav.selectRow(virtualRowIndex);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: LauncherScope(
              theme: LauncherTheme(accent: const Color(0xFF38BDF8)),
              strings: const AppStrings('en'),
              assetsRoot: '/unused',
              child: const Scaffold(body: SettingsPage()),
            ),
          ),
        ),
      );
      await tester.pump();

      // The row offers both controllers and names the one in use.
      String? inUse() => tester
          .widget<ConsoleSegmentedControl<int>>(
            find.byWidgetPredicate(
              (w) =>
                  w is ConsoleSegmentedControl<int> &&
                  w.label == 'Default virtual controller (InputPlumber)',
            ),
          )
          .valueLabel;

      // Initially falls back to config.toml default (Xbox 360).
      expect(container.read(globalTargetGamepadProvider), GamepadTarget.xb360);
      expect(inUse(), 'Xbox 360');

      // Change in GameConfig (Global) -> immediately reflected in Settings UI.
      await container
          .read(controllerProfileEditorProvider)
          .setTarget(null, GamepadTarget.ds5);
      await tester.pump(Duration.zero);
      await tester.pump();

      expect(container.read(globalTargetGamepadProvider), GamepadTarget.ds5);
      expect(inUse(), 'DualSense (Gyro + touchpad)');

      // Pressing A in Settings starts editing at the synced DualSense index,
      // and moving left + A saves Xbox 360 back to the controller profiles.
      final press = container.read(shellControllerProvider.notifier).navigate;
      press(NavKey.a);
      await tester.pump();
      expect(
        container.read(settingsNavProvider).editValue,
        GamepadTarget.ds5.index,
      );

      press(NavKey.left);
      press(NavKey.a);
      await tester.pump();
      await tester.pump();

      expect(store.profiles.global.targetGamepad, GamepadTarget.xb360);
      expect(
        container.read(controllerProfilesProvider).global.targetGamepad,
        GamepadTarget.xb360,
      );
      expect(config.saved, isEmpty);
      expect(container.read(globalTargetGamepadProvider), GamepadTarget.xb360);
      expect(inUse(), 'Xbox 360');

      // Let toast dismiss timer and Riverpod scheduled refresh settle.
      await tester.pump(const Duration(seconds: 5));
    },
  );

  test(
    'ControllerProfile keyboardNav serialization, equality, and override',
    () {
      expect(ControllerProfile.empty.keyboardNav, isNull);
      expect(ControllerProfile.empty.isEmpty, isTrue);

      final enabled = ControllerProfile.empty.withKeyboardNav(true);
      expect(enabled.isEmpty, isFalse);
      expect(enabled.keyboardNav, isTrue);
      expect(enabled.toJson(), {'keyboardNav': true});
      expect(ControllerProfile.fromJson(enabled.toJson()), enabled);
      expect(
        ControllerProfile.fromJson(enabled.toJson()).hashCode,
        enabled.hashCode,
      );

      final disabled = ControllerProfile.empty.withKeyboardNav(false);
      expect(disabled.isEmpty, isFalse);
      expect(disabled.keyboardNav, isFalse);
      expect(disabled, isNot(enabled));
      expect(ControllerProfile.fromJson(disabled.toJson()), disabled);

      // Game inherits from global, or overrides it explicitly.
      expect(ControllerProfile.empty.over(enabled).keyboardNav, isTrue);
      expect(disabled.over(enabled).keyboardNav, isFalse);
      expect(ControllerProfile.empty.keyboardNavOver(enabled), isTrue);
      expect(disabled.keyboardNavOver(enabled), isFalse);
      expect(
        ControllerProfile.empty.keyboardNavOver(ControllerProfile.empty),
        isFalse,
      );

      // Clearing returns to empty.
      expect(enabled.withKeyboardNav(null).isEmpty, isTrue);

      // ControllerProfiles.keyboardNavFor resolution.
      final profiles = ControllerProfiles(
        global: enabled,
        apps: {'game-off': disabled},
      );
      expect(profiles.keyboardNavFor(null), isTrue);
      expect(profiles.keyboardNavFor('game-inherit'), isTrue);
      expect(profiles.keyboardNavFor('game-off'), isFalse);
    },
  );

  test(
    'ControllerProfileEditor and ControllerProfileApplier apply keyboardNav',
    () async {
      final port = _FakeControllerProfilePort();
      final container = _container(port, ControllerProfiles.empty);
      final editor = container.read(controllerProfileEditorProvider);
      final applier = container.read(controllerProfileApplierProvider);

      await applier.restoreHome();
      expect(port.keyboardNavs, [false]);

      await editor.setKeyboardNav('steam:42', true);
      expect(
        container
            .read(controllerProfilesProvider)
            .forApp('steam:42')
            .keyboardNav,
        isTrue,
      );
      // Home is still active, so keyboardNav remains false on the port.
      expect(port.keyboardNavs, [false]);

      await applier.apply('steam:42');
      expect(port.keyboardNavs, [false, true]);

      await applier.restoreHome();
      expect(port.keyboardNavs, [false, true, false]);
    },
  );
}

class _RecordingConfig extends ConfigNotifier {
  _RecordingConfig([this.initial = const Settings()]);

  final Settings initial;
  final saved = <Settings>[];

  @override
  Future<LauncherConfig> build() async =>
      LauncherConfig(settings: initial, sections: const []);

  @override
  Future<void> saveSettings(Settings settings) async {
    saved.add(settings);
    state = AsyncData(LauncherConfig(settings: settings, sections: const []));
  }
}

class _FailingStore implements ControllerProfileStore {
  @override
  Future<ControllerProfiles> read() async => ControllerProfiles.empty;

  @override
  Future<void> write(ControllerProfiles profiles) async {
    throw const StoreException('disk full');
  }
}
