// Réglages rapides, Riverpod. Seul fichier qui choisit le backend ; les
// tests injectent un port factice et ne touchent jamais au bus.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/quick_menu/application/dbus_quick_settings_sources.dart';
import 'package:switch_launcher/src/features/quick_menu/application/linux_quick_settings.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';

QuickSettingsPort platformQuickSettings() {
  if (Platform.isLinux) {
    return LinuxQuickSettings(
      steamos: DBusSteamOsManager(),
      cpu: DBusPowerStationCpu(),
      logind: DBusLogindBrightness(),
    );
  }
  return const UnsupportedQuickSettings();
}

/// Fabrique du backend par défaut ; `test/flutter_test_config.dart` la remplace.
QuickSettingsPort Function() createQuickSettingsPort = platformQuickSettings;

/// Attentes du menu rapide ; les tests la remplacent.
final quickDelayProvider = Provider<Delay>((_) => Future<void>.delayed);

final quickSettingsPortProvider = Provider<QuickSettingsPort>((ref) {
  final port = createQuickSettingsPort();
  ref.onDispose(port.dispose);
  return port;
});
