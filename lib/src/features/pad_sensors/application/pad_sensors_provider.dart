import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_store.dart';
import 'package:switch_launcher/src/providers/pad_sensors_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

final padSensorsProvider = NotifierProvider<PadSensorsNotifier, PadSensors>(
  PadSensorsNotifier.new,
);

/// Sensors shown by the menu: read when it opens, updated optimistically on a
/// change, re-read after it. What was applied is remembered.
class PadSensorsNotifier extends Notifier<PadSensors> {
  @override
  PadSensors build() => PadSensors.unavailable;

  Future<void> load() async {
    if (!ref.mounted) return;
    final sensors = await ref.read(padSensorsPortProvider).read();
    if (!ref.mounted) return;
    state = sensors;
  }

  /// Throws [PadSensorsException].
  Future<void> toggle(PadSensor sensor) async {
    final next = !(state[sensor] ?? false);
    state = state.having(sensor, on: next);
    // Read before the write: the choice is saved even if the notifier goes.
    final port = ref.read(padSensorsPortProvider);
    final store = ref.read(padSensorsStoreProvider);
    try {
      await port.set(sensor, on: next);
    } on PadSensorsException {
      await load();
      rethrow;
    }
    await PadSensorsKeeper.remember(store, sensor, on: next);
    await load();
  }
}

/// Alive for the whole session, read once by the shell.
final padSensorsKeeperProvider = Provider<PadSensorsKeeper>((ref) {
  final keeper = PadSensorsKeeper(
    port: ref.watch(padSensorsPortProvider),
    store: ref.watch(padSensorsStoreProvider),
  );
  ref.onDispose(keeper.dispose);
  return keeper;
});

/// Puts the player's choice back at startup and each time the controller
/// returns. A sensor never switched from the menu is left alone.
class PadSensorsKeeper {
  PadSensorsKeeper({
    required PadSensorsPort port,
    required PadSensorsStore store,
    this.settle = const Duration(milliseconds: 1500),
  }) : _port = port,
       _store = store {
    _resets = _port.resets.listen(
      (_) {
        // The controller's parts return one after the other.
        _timer?.cancel();
        _timer = Timer(settle, apply);
      },
      onError: (Object error) =>
          Log.quickMenu.warning('pad sensors not followed', error),
    );
    unawaited(apply());
  }

  final PadSensorsPort _port;
  final PadSensorsStore _store;
  final Duration settle;
  late final StreamSubscription<void> _resets;
  Timer? _timer;

  Future<void> apply() async {
    final choice = await _store.read();
    if (choice == PadSensors.unavailable) return;
    final current = await _port.read();
    for (final sensor in PadSensor.values) {
      final wanted = choice[sensor];
      final actual = current[sensor];
      if (wanted == null || actual == null || wanted == actual) continue;
      try {
        await _port.set(sensor, on: wanted);
      } on PadSensorsException catch (error) {
        Log.quickMenu.warning('pad ${sensor.name} not restored', error);
      }
    }
  }

  static Future<void> remember(
    PadSensorsStore store,
    PadSensor sensor, {
    required bool on,
  }) async {
    try {
      await store.write((await store.read()).having(sensor, on: on));
    } on StoreException catch (error) {
      Log.quickMenu.warning('pad sensors choice not saved', error);
    }
  }

  void dispose() {
    _timer?.cancel();
    unawaited(_resets.cancel());
  }
}
