// Frames per second shown, Riverpod. The only file that picks the backend.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/energy/application/frame_rate_port.dart';
import 'package:switch_launcher/src/features/energy/application/linux_frame_rate.dart';
import 'package:switch_launcher/src/gamescope/gamescope_session.dart';

FrameRatePort platformFrameRate() {
  final path = Platform.environment['GAMESCOPE_STATS'];
  if (!Platform.isLinux ||
      !isGamescopeSession(Platform.environment) ||
      path == null ||
      path.isEmpty) {
    return const UnsupportedFrameRate();
  }
  return LinuxFrameRate(path: path);
}

/// Default factory; `test/flutter_test_config.dart` replaces it.
FrameRatePort Function() createFrameRatePort = platformFrameRate;

final frameRatePortProvider = Provider<FrameRatePort>(
  (_) => createFrameRatePort(),
);
