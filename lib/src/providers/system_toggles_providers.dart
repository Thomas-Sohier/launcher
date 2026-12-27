// The one place that chooses the implementation of the shared toggles.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/features/system_toggles/application/linux_system_toggles.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/gamescope/gamescope_session.dart';

SystemTogglesPort platformSystemToggles(Ref ref) {
  if (!Platform.isLinux) return const UnsupportedSystemToggles();
  final port = LinuxSystemToggles(
    openSession: isGamescopeSession(Platform.environment)
        ? () => LinuxX11Session.open(watchEvents: false)
        : null,
  );
  ref.onDispose(port.dispose);
  return port;
}

/// Default backend factory; `test/flutter_test_config.dart` replaces it.
SystemTogglesPort Function(Ref ref) createSystemTogglesPort =
    platformSystemToggles;

final systemTogglesPortProvider = Provider<SystemTogglesPort>(
  (ref) => createSystemTogglesPort(ref),
);
