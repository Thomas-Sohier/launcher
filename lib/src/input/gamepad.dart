// Layer 1 — gamepad button codes + device discovery (Annexe B, `gamepad.dart`).
//
// Button codes are the Linux `input-event-codes.h` values as reported by
// xpadneo / xone for an Xbox One controller (§7). BTN_MODE (0x13c) is the
// "Guide"/Xbox button — but note the spec warning: this is an *observed*
// value on the target pad, not a universal constant. Real bindings are always
// learned from evdev (see binding.dart), these names are only for readable
// logs and sensible defaults.

import 'dart:io';

/// Well-known EV_KEY codes for Xbox-style pads.
class GamepadCode {
  static const int btnSouth = 0x130; // A
  static const int btnEast = 0x131; // B
  static const int btnNorth = 0x133; // Y
  static const int btnWest = 0x134; // X
  static const int btnTl = 0x136; // LB / L1
  static const int btnTr = 0x137; // RB / R1
  static const int btnSelect = 0x13a; // View / "-"
  static const int btnStart = 0x13b; // Menu / "+"
  static const int btnMode = 0x13c; // Guide / Xbox button
  static const int btnThumbl = 0x13d; // L3
  static const int btnThumbr = 0x13e; // R3

  // D-pad as buttons (some drivers) — otherwise arrives as ABS_HAT0X/Y.
  static const int btnDpadUp = 0x220;
  static const int btnDpadDown = 0x221;
  static const int btnDpadLeft = 0x222;
  static const int btnDpadRight = 0x223;

  const GamepadCode._();

  static const Map<int, String> names = {
    btnSouth: 'A',
    btnEast: 'B',
    btnNorth: 'Y',
    btnWest: 'X',
    btnTl: 'LB',
    btnTr: 'RB',
    btnSelect: 'View',
    btnStart: 'Menu',
    btnMode: 'Guide',
    btnThumbl: 'L3',
    btnThumbr: 'R3',
    btnDpadUp: 'DPad-Up',
    btnDpadDown: 'DPad-Down',
    btnDpadLeft: 'DPad-Left',
    btnDpadRight: 'DPad-Right',
  };

  /// Human-readable label for a key code, falling back to hex.
  static String label(int code) =>
      names[code] ?? '0x${code.toRadixString(16)}';
}

/// A discovered input device node with a friendly name.
class InputDeviceInfo {
  const InputDeviceInfo({
    required this.eventPath,
    required this.name,
    required this.isGamepad,
  });

  /// Absolute path to the /dev/input/eventN node.
  final String eventPath;

  /// Stable-ish name derived from the by-id symlink, when available.
  final String name;

  /// True if discovery classified this as a joystick/gamepad.
  final bool isGamepad;

  @override
  String toString() =>
      'InputDeviceInfo($name -> $eventPath, gamepad:$isGamepad)';
}

/// Discovers input devices, preferring the stable `/dev/input/by-id/` names.
///
/// Gamepads are matched via the `*-event-joystick` convention (§7 / Annexe B).
/// This is deliberately synchronous filesystem work — it is cheap and runs
/// inside the input isolate at startup and on hotplug rescans.
class InputDiscovery {
  static const String _byId = '/dev/input/by-id';
  static const String _devInput = '/dev/input';

  /// Returns every readable event device, gamepads flagged.
  static List<InputDeviceInfo> scan() {
    final results = <String, InputDeviceInfo>{}; // keyed by resolved event path

    final byId = Directory(_byId);
    if (byId.existsSync()) {
      for (final link in byId.listSync()) {
        if (link is! Link) continue;
        final name = link.path.split('/').last;
        String resolved;
        try {
          resolved = link.resolveSymbolicLinksSync();
        } on FileSystemException {
          continue;
        }
        if (!resolved.contains('/event')) continue;
        final isPad = name.endsWith('-event-joystick') ||
            name.toLowerCase().contains('gamepad') ||
            name.toLowerCase().contains('xbox') ||
            name.toLowerCase().contains('x-box');
        results[resolved] = InputDeviceInfo(
          eventPath: resolved,
          name: name,
          isGamepad: isPad,
        );
      }
    }

    // Fall back to raw event nodes for anything not covered by by-id.
    final dev = Directory(_devInput);
    if (dev.existsSync()) {
      for (final ent in dev.listSync()) {
        final base = ent.path.split('/').last;
        if (!base.startsWith('event')) continue;
        results.putIfAbsent(
          ent.path,
          () => InputDeviceInfo(
            eventPath: ent.path,
            name: base,
            isGamepad: false, // unknown without ioctl(EVIOCGBIT) — see TODO.
          ),
        );
      }
    }

    final list = results.values.toList()
      ..sort((a, b) {
        if (a.isGamepad != b.isGamepad) return a.isGamepad ? -1 : 1;
        return a.eventPath.compareTo(b.eventPath);
      });
    return list;
    // TODO(hotplug): classify raw nodes via ioctl(EVIOCGBIT, EV_KEY) to detect
    // gamepad capability bits when the by-id symlink is absent (Annexe B).
  }

  /// The event paths we will listen on: all detected gamepads, plus every
  /// keyboard-capable node (for the keyboard fallback binding, §7).
  static List<String> listenTargets() {
    final all = scan();
    final pads = all.where((d) => d.isGamepad).map((d) => d.eventPath);
    // Without capability probing we can't cheaply detect keyboards, so we also
    // listen on all remaining event nodes; passive reads are harmless.
    final others = all.where((d) => !d.isGamepad).map((d) => d.eventPath);
    return {...pads, ...others}.toList();
  }
}
