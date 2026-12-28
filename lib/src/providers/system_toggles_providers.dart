// The one place that chooses the implementation of the shared toggles.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/system_toggles/application/linux_system_toggles.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';

SystemTogglesPort platformSystemToggles(Ref ref) {
  if (!Platform.isLinux) return const UnsupportedSystemToggles();
  final port = LinuxSystemToggles(
    session: ref.watch(gamescopeRootX11Provider),
    ownsSession: false,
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
