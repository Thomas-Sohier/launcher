// Switching to the desktop session (see features/desktop_mode). The only
// place that knows which backends exist.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/desktop_mode/application/desktop_mode_port.dart';
import 'package:switch_launcher/src/features/desktop_mode/application/linux_desktop_mode.dart';

DesktopModePort platformDesktopMode() {
  if (Platform.isLinux) return LinuxDesktopMode();
  return const UnsupportedDesktopMode();
}

/// Factory of the default backend. `test/flutter_test_config.dart` swaps it so
/// no test opens the session bus.
DesktopModePort Function() createDesktopModePort = platformDesktopMode;

final desktopModePortProvider = Provider<DesktopModePort>(
  (_) => createDesktopModePort(),
);

/// Asked once per session: steamos-manager does not come and go.
final desktopModeAvailableProvider = FutureProvider<bool>(
  (ref) => ref.watch(desktopModePortProvider).isAvailable(),
);
