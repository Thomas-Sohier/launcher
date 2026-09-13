// Layer 1 — gamepad button codes + device discovery (Annexe B, `gamepad.dart`).
//
// Button codes are the Linux `input-event-codes.h` values as reported by
// xpadneo / xone for an Xbox One controller (§7). BTN_MODE (0x13c) is the
// "Guide"/Xbox button — but note the spec warning: this is an *observed*
// value on the target pad, not a universal constant. Real bindings are always
// learned from evdev (see binding.dart), these names are only for readable
// logs and sensible defaults.

import 'dart:io';
import 'package:flutter/foundation.dart';

/// Well-known EV_KEY codes for Xbox, PlayStation and Switch pads on Linux.
class GamepadCode {
  static const int btnSouth = 0x130; // A / Croix / B (Nintendo)
  static const int btnEast = 0x131; // B / Rond / A (Nintendo)
  static const int btnNorth = 0x133; // Y / Triangle / X (Nintendo)
  static const int btnWest = 0x134; // X / Carré / Y (Nintendo)
  static const int btnTl = 0x136; // LB / L1 / L
  static const int btnTr = 0x137; // RB / R1 / R
  static const int btnSelect = 0x13a; // View / Share / "-" / Select
  static const int btnStart = 0x13b; // Menu / Options / "+" / Start
  static const int btnMode = 0x13c; // Guide / Xbox / PS / Home
  static const int btnThumbl = 0x13d; // L3 (Left stick click)
  static const int btnThumbr = 0x13e; // R3 (Right stick click)

  // D-pad émis sous forme de boutons (selon les drivers/firmwares)
  static const int btnDpadUp = 0x220;
  static const int btnDpadDown = 0x221;
  static const int btnDpadLeft = 0x222;
  static const int btnDpadRight = 0x223;

  const GamepadCode._();

  static const Map<int, String> names = {
    btnSouth: 'A / Cross',
    btnEast: 'B / Circle',
    btnNorth: 'Y / Triangle',
    btnWest: 'X / Square',
    btnTl: 'LB / L1',
    btnTr: 'RB / R1',
    btnSelect: 'View / Minus / Select',
    btnStart: 'Menu / Plus / Start',
    btnMode: 'Guide / Home',
    btnThumbl: 'L3',
    btnThumbr: 'R3',
    btnDpadUp: 'DPad-Up',
    btnDpadDown: 'DPad-Down',
    btnDpadLeft: 'DPad-Left',
    btnDpadRight: 'DPad-Right',
  };

  /// Libellé lisible pour les logs et l'UI, avec repli hexadécimal.
  static String label(int code) => names[code] ?? '0x${code.toRadixString(16)}';
}

/// Nœud d'entrée identifié avec nom constructeur et classification matérielle.
@immutable
class InputDeviceInfo {
  const InputDeviceInfo({
    required this.eventPath,
    required this.name,
    required this.isGamepad,
  });

  /// Chemin absolu vers le descripteur Linux `/dev/input/eventN`.
  final String eventPath;

  /// Nom convivial du matériel (extrait de /sys ou by-id).
  final String name;

  /// Vrai si le périphérique a été formellement classifié comme manette/joystick.
  final bool isGamepad;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InputDeviceInfo &&
          runtimeType == other.runtimeType &&
          eventPath == other.eventPath &&
          name == other.name &&
          isGamepad == other.isGamepad;

  @override
  int get hashCode => Object.hash(eventPath, name, isGamepad);

  @override
  String toString() => 'InputDeviceInfo($name -> $eventPath, gamepad:$isGamepad)';
}

/// Détecte les périphériques d'entrée avec support complet USB + Bluetooth.
class InputDiscovery {
  static const String _byId = '/dev/input/by-id';
  static const String _devInput = '/dev/input';
  static const String _sysInput = '/sys/class/input';

  // Mots-clés représentatifs d'une manette de jeu sous Linux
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

          final isPad = _matchesGamepad(linkName) || _matchesGamepad(displayName);

          results[resolved] = InputDeviceInfo(
            eventPath: resolved,
            name: displayName,
            isGamepad: isPad,
          );
        }
      } catch (_) {
        // En cas d'erreur de lecture du répertoire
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
      } catch (_) {}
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
    } catch (_) {}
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
