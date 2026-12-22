import 'dart:io';
import 'package:launcher_input/launcher_input.dart';

/// Détecte les périphériques d'entrée avec support complet USB + Bluetooth.
class InputDiscovery {
  static const String _byId = '/dev/input/by-id';
  static const String _devInput = '/dev/input';
  static const String _sysInput = '/sys/class/input';

  // Mots-clés représentatifs d'une manette de jeu sous Linux
  /// Dernier diagnostic de découverte, conservé pour l'UI de gestion.
  static String? lastError;

  static const List<String> _gamepadKeywords = [
    'joystick',
    'gamepad',
    'controller',
    'xbox',
    'x-box',
    'dualshock',
    'dualsense',
    'wireless controller',
    'pro controller',
    'joy-con',
    '8bitdo',
    'stadia',
    'steam deck',
  ];

  /// Scanne le système pour lister tous les périphériques d'entrée disponibles.
  static List<InputDeviceInfo> scan() {
    lastError = null;
    final results = <String, InputDeviceInfo>{};

    // 1. Première passe : Nœuds stables USB via `/dev/input/by-id/`
    final byIdDir = Directory(_byId);
    if (byIdDir.existsSync()) {
      try {
        for (final link in byIdDir.listSync()) {
          if (link is! Link) continue;
          final linkName = link.path.split('/').last;

          String resolved;
          try {
            resolved = link.resolveSymbolicLinksSync();
          } on FileSystemException {
            continue; // Symlink brisé
          }

          if (!resolved.contains('/event')) continue;

          final eventNode = resolved.split('/').last;
          final sysName = _readSysDeviceName(eventNode);
          final displayName = sysName.isNotEmpty ? sysName : linkName;

          final isPad =
              _matchesGamepad(linkName) || _matchesGamepad(displayName);

          results[resolved] = InputDeviceInfo(
            eventPath: resolved,
            name: displayName,
            isGamepad: isPad,
          );
        }
      } catch (error) {
        lastError = 'Cannot inspect $_byId: $error';
      }
    }

    // 2. Seconde passe : Nœuds directs `/dev/input/event*` (Crucial pour le Bluetooth !)
    final devDir = Directory(_devInput);
    if (devDir.existsSync()) {
      try {
        for (final entity in devDir.listSync()) {
          final eventNode = entity.path.split('/').last;
          if (!eventNode.startsWith('event')) continue;

          // Si le nœud n'a pas déjà été identifié via by-id
          results.putIfAbsent(entity.path, () {
            final sysName = _readSysDeviceName(eventNode);
            final displayName = sysName.isNotEmpty ? sysName : eventNode;
            final isPad = _matchesGamepad(displayName);

            return InputDeviceInfo(
              eventPath: entity.path,
              name: displayName,
              isGamepad: isPad,
            );
          });
        }
      } catch (error) {
        lastError ??= 'Cannot inspect $_devInput: $error';
      }
    }

    // Tri stable : Manettes en tête, puis ordre naturel des nœuds
    final list = results.values.toList()
      ..sort((a, b) {
        if (a.isGamepad != b.isGamepad) return a.isGamepad ? -1 : 1;
        return a.eventPath.compareTo(b.eventPath);
      });

    return list;
  }

  /// Récupère le nom matériel réel exposé par le kernel dans sysfs.
  /// Fonctionne à 100% sur USB et Bluetooth sans nécessiter d'appel ioctl FFI.
  static String _readSysDeviceName(String eventNode) {
    try {
      final nameFile = File('$_sysInput/$eventNode/device/name');
      if (nameFile.existsSync()) {
        final line = nameFile.readAsStringSync().trim();
        return line;
      }
    } on FileSystemException {
      // Nœud débranché ou illisible : le nom reste inconnu.
    }
    return '';
  }

  static bool _matchesGamepad(String str) {
    final lower = str.toLowerCase();
    for (var i = 0; i < _gamepadKeywords.length; i++) {
      if (lower.contains(_gamepadKeywords[i])) return true;
    }
    return false;
  }

  /// Liste ordonnée et dédoublonnée de tous les chemins à écouter (manettes en priorité).
  static List<String> listenTargets() {
    final all = scan();
    final targets = <String>{};
    for (var i = 0; i < all.length; i++) {
      targets.add(all[i].eventPath);
    }
    return targets.toList(growable: false);
  }
}
