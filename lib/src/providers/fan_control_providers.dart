// Modular fan control provider; only this file checks Platform.isLinux.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_hardware/launcher_hardware.dart';

export 'package:launcher_hardware/launcher_hardware.dart'
    show FanControlException, FanControlPort, FanMode, FanReading;

FanControlPort platformFanControl() =>
    Platform.isLinux ? LinuxFanControl() : const UnsupportedFanControl();

/// Default factory; tests override with a fake or unsupported port.
FanControlPort Function() createFanControlPort = platformFanControl;

final fanControlPortProvider = Provider<FanControlPort>((ref) {
  final port = createFanControlPort();
  ref.onDispose(() => unawaited(port.dispose()));
  return port;
});
