// Controller sensors (touchpad, gyroscope), Riverpod. The only file choosing
// the backend; tests inject a fake port.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input_inputplumber/launcher_input_inputplumber.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/inputplumber_pad_sensors.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_store.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

/// [inputPlumber]: the service was found on the system bus at startup, which
/// only happens on Linux.
PadSensorsPort platformPadSensors({required bool inputPlumber}) => inputPlumber
    ? InputPlumberPadSensors(DBusInputPlumberFilterSource())
    : const UnsupportedPadSensors();

/// Default factory; `test/flutter_test_config.dart` replaces it.
PadSensorsPort Function({required bool inputPlumber}) createPadSensorsPort =
    platformPadSensors;

final padSensorsPortProvider = Provider<PadSensorsPort>((ref) {
  final port = createPadSensorsPort(
    inputPlumber: ref.watch(inputPlumberPresentProvider),
  );
  ref.onDispose(port.dispose);
  return port;
});

final padSensorsStoreProvider = Provider<PadSensorsStore>(
  (_) => PadSensorsStore.createDefault(),
);
