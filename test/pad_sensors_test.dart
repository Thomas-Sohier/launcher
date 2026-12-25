import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_inputplumber/launcher_input_inputplumber.dart';
import 'package:logging/logging.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/features/quick_menu/application/inputplumber_pad_sensors.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_store.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/pad_sensors_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

const _touchpad = 'hidraw://hidraw1';
const _pad = 'hidraw://hidraw2';
const _gyro = 'iio://iio:device0';

/// As read on a Legion Go (InputPlumber 0.86.1), refusals included.
class _Source implements InputPlumberFilterSource {
  Map<String, List<String>> filterable = {
    'evdev://event3': [],
    _touchpad: [
      'Touchpad:RightPad:Touch:Button:Press',
      'Touchpad:RightPad:Touch:Motion',
      'Gamepad:Trigger:RightTouchpadForce',
    ],
    _pad: ['Gamepad:Button:South', 'Gyroscope:Left', 'Accelerometer:Left'],
    _gyro: ['Gyroscope:Center'],
  };

  /// The default filter names a capability the source does not have.
  Map<String, List<String>> filtered = {
    _pad: ['Gyroscope:Left', 'Accelerometer:Left'],
    _gyro: ['Gyroscope:Center', 'Accelerometer:Center'],
  };
  final writes = <Map<String, List<String>>>[];
  bool broken = false;
  bool deaf = false;

  /// Capabilities silently dropped when added, or kept stuck when removed.
  Set<String> silentlyDropOnAdd = {};
  Map<String, List<String>> stuckFiltered = {};
  final controller = StreamController<void>.broadcast(sync: true);

  static String _announced(String name) => name.replaceFirstMapped(
    RegExp(r'^(Touchpad:\w+):'),
    (m) => '${m[1]}:Touch:',
  );

  void _check() {
    if (broken) throw const InputPlumberException('gone');
  }

  @override
  Future<Map<String, List<String>>> filterableEvents() async {
    _check();
    return filterable;
  }

  @override
  Future<Map<String, List<String>>> filteredEvents() async {
    _check();
    return filtered;
  }

  @override
  Future<void> setFilteredEvents(Map<String, List<String>> events) async {
    _check();
    writes.add(events);
    if (events.values.expand((e) => e).any((e) => e.contains(':Touch:'))) {
      throw const InputPlumberException('Invalid Capability');
    }
    final next = {
      for (final e in events.entries) e.key: [...e.value.map(_announced)],
    };
    // A foreign capability is refused without telling the caller.
    final valid = next.entries.every(
      (e) => e.value.every((filterable[e.key] ?? const []).contains),
    );
    if (valid && !deaf) {
      final applied = <String, List<String>>{};
      for (final e in next.entries) {
        final kept = [
          for (final cap in e.value)
            if (!silentlyDropOnAdd.contains(cap)) cap,
        ];
        if (kept.isNotEmpty) applied[e.key] = kept;
      }
      for (final e in stuckFiltered.entries) {
        applied.putIfAbsent(e.key, () => []).addAll(e.value);
      }
      filtered = applied;
    }
  }

  @override
  Stream<void> get resets => controller.stream;

  @override
  Future<void> close() => controller.close();
}

class _Port implements PadSensorsPort {
  _Port() {
    addTearDown(closeSinks);
  }

  /// Closes what this fake created.
  Future<void> closeSinks() => controller.close();

  PadSensors state = const PadSensors(touchpad: true, gyroscope: false);
  final calls = <String>[];
  bool fail = false;
  final controller = StreamController<void>.broadcast(sync: true);

  @override
  Future<PadSensors> read() async => state;

  @override
  Future<void> set(PadSensor sensor, {required bool on}) async {
    if (fail) {
      throw PadSensorsException(sensor, 'The touchpad could not be switched');
    }
    calls.add('${sensor.name}:$on');
    state = state.having(sensor, on: on);
  }

  @override
  Stream<void> get resets => controller.stream;

  @override
  Future<void> dispose() async {}
}

void main() {
  group('InputPlumber', () {
    test('reads the state of the console', () async {
      expect(
        await InputPlumberPadSensors(_Source()).read(),
        const PadSensors(touchpad: true, gyroscope: false),
      );
    });

    test('touchpad off, then on, leaves the motion filter alone', () async {
      final source = _Source();
      final port = InputPlumberPadSensors(source);
      await port.set(PadSensor.touchpad, on: false);
      expect(source.writes.single, {
        _touchpad: [
          'Touchpad:RightPad:Button:Press',
          'Touchpad:RightPad:Motion',
          'Gamepad:Trigger:RightTouchpadForce',
        ],
        _pad: ['Gyroscope:Left', 'Accelerometer:Left'],
        _gyro: ['Gyroscope:Center'],
      });
      expect(
        await port.read(),
        const PadSensors(touchpad: false, gyroscope: false),
      );
      await port.set(PadSensor.touchpad, on: true);
      expect(source.writes.last.keys, [_pad, _gyro]);
      expect((await port.read()).touchpad, isTrue);
    });

    test('gyroscope on keeps the touchpad off', () async {
      final port = InputPlumberPadSensors(_Source());
      // Not awaited in turn: the writes must not overwrite each other.
      await Future.wait([
        port.set(PadSensor.touchpad, on: false),
        port.set(PadSensor.gyroscope, on: true),
      ]);
      expect(
        await port.read(),
        const PadSensors(touchpad: false, gyroscope: true),
      );
    });

    test('a silent refusal and a lost service are typed failures', () async {
      final source = _Source()..deaf = true;
      final port = InputPlumberPadSensors(source);
      final failure = throwsA(isA<PadSensorsException>());
      await expectLater(port.set(PadSensor.touchpad, on: false), failure);
      source.broken = true;
      await expectLater(port.set(PadSensor.touchpad, on: false), failure);
      expect(await port.read(), PadSensors.unavailable);
    });

    test(
      'a partial silent refusal when disabling touchpad logs refused capabilities and throws',
      () async {
        final source = _Source()
          ..silentlyDropOnAdd = {'Touchpad:RightPad:Touch:Motion'};
        final port = InputPlumberPadSensors(source);
        final warnings = <String>[];
        final sub = Log.quickMenu.onRecord.listen((r) {
          if (r.level >= Level.WARNING) warnings.add(r.message);
        });
        addTearDown(sub.cancel);

        await expectLater(
          port.set(PadSensor.touchpad, on: false),
          throwsA(
            isA<PadSensorsException>().having(
              (e) => e.sensor,
              'sensor',
              PadSensor.touchpad,
            ),
          ),
        );
        expect(warnings, contains(contains('Touchpad:RightPad:Motion')));
      },
    );

    test(
      'a partial silent refusal when enabling touchpad is caught even if another event is unblocked',
      () async {
        final source = _Source();
        final port = InputPlumberPadSensors(source);
        await port.set(PadSensor.touchpad, on: false);

        // InputPlumber removes Motion (so read() alone would consider touchpad
        // on) but silently leaves Button:Press filtered.
        source.stuckFiltered = {
          _touchpad: ['Touchpad:RightPad:Touch:Button:Press'],
        };
        final warnings = <String>[];
        final sub = Log.quickMenu.onRecord.listen((r) {
          if (r.level >= Level.WARNING) warnings.add(r.message);
        });
        addTearDown(sub.cancel);

        await expectLater(
          port.set(PadSensor.touchpad, on: true),
          throwsA(isA<PadSensorsException>()),
        );
        expect(warnings, contains(contains('Touchpad:RightPad:Button:Press')));
      },
    );

    test('a console without sensors has no tile', () async {
      final source = _Source()
        ..filterable = {
          _pad: ['Gamepad:Button:South'],
        };
      expect(
        await InputPlumberPadSensors(source).read(),
        PadSensors.unavailable,
      );
    });
  });

  test('the unsupported backend fails cleanly', () async {
    const port = UnsupportedPadSensors();
    expect(await port.read(), PadSensors.unavailable);
    await expectLater(
      port.set(PadSensor.gyroscope, on: true),
      throwsA(isA<PadSensorsException>()),
    );
  });

  test('the choice survives on disk; a damaged file is no choice', () async {
    final dir = await Directory.systemTemp.createTemp('pad_sensors');
    addTearDown(() => dir.delete(recursive: true));
    final store = FilePadSensorsStore(path: '${dir.path}/a/pad_sensors.json');
    expect(await store.read(), PadSensors.unavailable);
    await store.write(const PadSensors(touchpad: false));
    expect(await store.read(), const PadSensors(touchpad: false));
    await File(store.path).writeAsString('{');
    expect(await store.read(), PadSensors.unavailable);
  });

  group('keeper', () {
    test('restores the choice at startup and when the pad returns', () async {
      final port = _Port();
      final keeper = PadSensorsKeeper(
        port: port,
        store: MemoryPadSensorsStore(const PadSensors(touchpad: false)),
        settle: Duration.zero,
      );
      addTearDown(keeper.dispose);
      await pumpEventQueue();
      expect(port.calls, ['touchpad:false']);
      // Already right: nothing is written.
      port.controller.add(null);
      await pumpEventQueue();
      expect(port.calls, hasLength(1));
      port.state = const PadSensors(touchpad: true, gyroscope: false);
      port.controller
        ..add(null)
        ..add(null);
      await pumpEventQueue();
      expect(port.calls, ['touchpad:false', 'touchpad:false']);
    });

    test('never touches a sensor the player did not switch', () async {
      final port = _Port();
      final keeper = PadSensorsKeeper(
        port: port,
        store: MemoryPadSensorsStore(),
      );
      addTearDown(keeper.dispose);
      await pumpEventQueue();
      expect(port.calls, isEmpty);
    });
  });

  group('quick menu', () {
    Future<(ProviderContainer, ShellController, MemoryPadSensorsStore)> open(
      _Port port,
    ) async {
      final input = ManualInputService();
      await input.start([]);
      final store = MemoryPadSensorsStore();
      final container = ProviderContainer(
        overrides: [
          inputServiceProvider.overrideWithValue(input),
          appControllerProvider.overrideWithValue(null),
          compositorWarningProvider.overrideWithValue(null),
          padSensorsPortProvider.overrideWithValue(port),
          padSensorsStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await input.dispose();
      });
      final shell = container.read(shellControllerProvider.notifier)
        ..navigate(NavKey.quickMenu);
      await pumpEventQueue();
      // The sensor tiles sit under Advanced, the first row on offer here.
      expect(container.read(quickMenuProvider), QuickRow.advanced);
      shell
        ..navigate(NavKey.a)
        ..navigate(NavKey.down);
      return (container, shell, store);
    }

    test('two tiles on a line, A flips and remembers', () async {
      final port = _Port();
      final (c, shell, store) = await open(port);
      expect(c.read(quickMenuProvider), QuickRow.touchpad);
      shell.navigate(NavKey.a);
      await pumpEventQueue();
      expect(c.read(padSensorsProvider).touchpad, isFalse);
      shell.navigate(NavKey.right);
      expect(c.read(quickMenuProvider), QuickRow.gyroscope);
      shell.navigate(NavKey.a);
      await pumpEventQueue();
      expect(port.calls, ['touchpad:false', 'gyroscope:true']);
      expect(store.choice, const PadSensors(touchpad: false, gyroscope: true));
    });

    test('a failure shows a toast and is not remembered', () async {
      final port = _Port()..fail = true;
      final (c, shell, store) = await open(port);
      shell.navigate(NavKey.a);
      await pumpEventQueue();
      expect(c.read(toastProvider), isNotNull);
      expect(c.read(padSensorsProvider).touchpad, isTrue);
      expect(store.choice, PadSensors.unavailable);
    });
  });
}
