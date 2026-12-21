// Radios (Wi-Fi, Bluetooth, mode avion), Riverpod. Seul fichier qui choisit le
// backend ; les tests injectent un port factice et ne lancent aucune commande.
//
// Ajouter une cible : `<os>_connectivity.dart` implémentant
// `ConnectivityPort`, une branche ci-dessous, son test d'argv.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/linux_connectivity.dart';

ConnectivityPort platformConnectivity() {
  if (Platform.isLinux) return LinuxConnectivity();
  return const UnsupportedConnectivity();
}

/// Fabrique du backend par défaut ; `test/flutter_test_config.dart` la remplace.
ConnectivityPort Function() createConnectivityPort = platformConnectivity;

final connectivityPortProvider = Provider<ConnectivityPort>(
  (_) => createConnectivityPort(),
);
