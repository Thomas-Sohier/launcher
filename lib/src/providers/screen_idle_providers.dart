// Keeps the screen awake while the controller is in use (see
// features/idle). The only place that knows which idle backends exist.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/idle/application/linux_screen_idle.dart';
import 'package:switch_launcher/src/features/idle/application/screen_idle_port.dart';

ScreenIdlePort platformScreenIdle() {
  if (Platform.isLinux) return LinuxScreenIdle();
  return const UnsupportedScreenIdle();
}

/// Factory of the default backend. `test/flutter_test_config.dart` swaps it so
/// no test opens the session bus.
ScreenIdlePort Function() createScreenIdlePort = platformScreenIdle;

final screenIdlePortProvider = Provider<ScreenIdlePort>((ref) {
  final port = createScreenIdlePort();
  ref.onDispose(port.dispose);
  return port;
});
