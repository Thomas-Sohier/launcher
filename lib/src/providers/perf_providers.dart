// Réglages d'affichage et overlay de performance, Riverpod. Seul fichier qui
// choisit le backend ; les tests injectent un port factice.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/linux_display_perf.dart';
import 'package:switch_launcher/src/features/quick_menu/application/linux_perf_overlay.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';

String? _env(String name) {
  final v = Platform.environment[name];
  return v == null || v.isEmpty ? null : v;
}

DisplayPerfPort platformDisplayPerf() {
  if (Platform.isLinux && _env('GAMESCOPE_WAYLAND_DISPLAY') != null) {
    return LinuxDisplayPerf(
      openSession: () => LinuxX11Session.open(),
      vrsConfigPath: _env('RADV_FORCE_VRS_CONFIG_FILE'),
    );
  }
  return const UnsupportedDisplayPerf();
}

PerfOverlayPort platformPerfOverlay() {
  if (Platform.isLinux && _env('MANGOHUD_CONFIGFILE') != null) {
    return LinuxPerfOverlay(configPath: _env('MANGOHUD_CONFIGFILE'));
  }
  return const UnsupportedPerfOverlay();
}

/// Fabriques par défaut ; `test/flutter_test_config.dart` les remplace.
DisplayPerfPort Function() createDisplayPerfPort = platformDisplayPerf;
PerfOverlayPort Function() createPerfOverlayPort = platformPerfOverlay;

final displayPerfPortProvider = Provider<DisplayPerfPort>((ref) {
  final port = createDisplayPerfPort();
  if (port is LinuxDisplayPerf) ref.onDispose(port.close);
  return port;
});

final perfOverlayPortProvider = Provider<PerfOverlayPort>(
  (_) => createPerfOverlayPort(),
);
