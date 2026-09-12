// Layer 1 — binding model, detector and learning mode (Annexe B, `binding.dart`).
//
// A "binding" is the physical gesture that triggers the Guide action (§7).
// Three kinds are supported, because a single Guide button is risky when an
// app forwards inputs to a remote host (Moonlight → Steam Big Picture):
//
//   * simple   — one key, on press.
//   * combo    — a set of keys held simultaneously (e.g. Start+Select).
//   * longPress— one key held for >= a threshold.
//
// The detector is fed the *decoded* EV_KEY events (press/release) and emits a
// single event per completed gesture. It is deliberately pure (no I/O, no
// timers of its own beyond a monotonic clock hook) so it is unit-testable.

import 'evdev_ffi.dart';
import 'gamepad.dart';

enum BindingKind { simple, combo, longPress }

/// An immutable, serialisable binding definition (stored in config.toml).
class Binding {
  const Binding({
    required this.kind,
    required this.codes,
    this.longPress = const Duration(milliseconds: 600),
  });

  final BindingKind kind;

  /// Key codes involved. For [BindingKind.simple] and [BindingKind.longPress]
  /// there is exactly one; for [BindingKind.combo] there are two or more.
  final List<int> codes;

  /// Hold threshold for [BindingKind.longPress].
  final Duration longPress;

  /// A sensible default matching the spec example: Guide button, single press.
  factory Binding.guideButton() =>
      const Binding(kind: BindingKind.simple, codes: [GamepadCode.btnMode]);

  /// Moonlight-friendly default: View + Menu held together (rarely forwarded
  /// as a pair, §7).
  factory Binding.startSelectCombo() => const Binding(
        kind: BindingKind.combo,
        codes: [GamepadCode.btnSelect, GamepadCode.btnStart],
      );

  /// Serialises to the compact string form used in config.toml, e.g.
  /// `simple:0x13c`, `combo:0x13a+0x13b`, `long:0x13c@600`.
  String encode() {
    final hex = codes.map((c) => '0x${c.toRadixString(16)}').join('+');
    switch (kind) {
      case BindingKind.simple:
        return 'simple:$hex';
      case BindingKind.combo:
        return 'combo:$hex';
      case BindingKind.longPress:
        return 'long:$hex@${longPress.inMilliseconds}';
    }
  }

  /// Parses the string form produced by [encode]. Also accepts the legacy
  /// `GAMEPAD_BTN_MODE` token from the spec's example config.
  static Binding decode(String raw) {
    final s = raw.trim();
    if (s == 'GAMEPAD_BTN_MODE') return Binding.guideButton();

    final colon = s.indexOf(':');
    if (colon < 0) {
      throw FormatException('Invalid binding: "$raw"');
    }
    final kindStr = s.substring(0, colon);
    var rest = s.substring(colon + 1);
    var ms = 600;
    if (kindStr == 'long') {
      final at = rest.indexOf('@');
      if (at >= 0) {
        ms = int.parse(rest.substring(at + 1));
        rest = rest.substring(0, at);
      }
    }
    final codes = rest.split('+').map(_parseCode).toList();
    switch (kindStr) {
      case 'simple':
        return Binding(kind: BindingKind.simple, codes: codes);
      case 'combo':
        return Binding(kind: BindingKind.combo, codes: codes);
      case 'long':
        return Binding(
          kind: BindingKind.longPress,
          codes: codes,
          longPress: Duration(milliseconds: ms),
        );
      default:
        throw FormatException('Unknown binding kind: "$kindStr"');
    }
  }

  static int _parseCode(String t) {
    final v = t.trim();
    return v.startsWith('0x')
        ? int.parse(v.substring(2), radix: 16)
        : int.parse(v);
  }

  String describe() {
    final labels = codes.map(GamepadCode.label).join(' + ');
    switch (kind) {
      case BindingKind.simple:
        return labels;
      case BindingKind.combo:
        return '$labels (held together)';
      case BindingKind.longPress:
        return '$labels (hold ${longPress.inMilliseconds} ms)';
    }
  }

  @override
  String toString() => 'Binding(${encode()})';
}

/// Tracks the current pressed-key set and decides when a [Binding] fires.
///
/// [nowMs] is injected so tests can drive time deterministically; in
/// production it is a monotonic millisecond clock.
class BindingDetector {
  BindingDetector(this.bindings, {int Function()? nowMs})
      : _now = nowMs ?? _defaultClock;

  List<Binding> bindings;
  final int Function() _now;

  final Set<int> _pressed = {};
  // For long-press: code -> press timestamp; and which bindings have already
  // fired for the current hold (so we don't re-fire on autorepeat).
  final Map<int, int> _pressedAt = {};
  final Set<Binding> _firedThisHold = {};

  static int _defaultClock() => DateTime.now().millisecondsSinceEpoch;

  /// Feeds one decoded event. Returns the binding that fired, or null.
  ///
  /// Semantics:
  ///  * simple  — fires on the key's press edge.
  ///  * combo   — fires the instant the last key of the set becomes pressed.
  ///  * long    — fires when [feedTick] observes the hold reaching threshold;
  ///              the press itself does not fire.
  Binding? feed(InputEvent e) {
    if (!e.isKey) return null;

    if (e.isPress) {
      final wasPressed = _pressed.contains(e.code);
      _pressed.add(e.code);
      _pressedAt.putIfAbsent(e.code, () => _now());
      if (wasPressed) return null; // autorepeat, ignore edges

      for (final b in bindings) {
        switch (b.kind) {
          case BindingKind.simple:
            if (b.codes.single == e.code) return b;
            break;
          case BindingKind.combo:
            if (b.codes.contains(e.code) &&
                b.codes.every(_pressed.contains)) {
              return b;
            }
            break;
          case BindingKind.longPress:
            break; // handled by feedTick
        }
      }
    } else if (e.isRelease) {
      _pressed.remove(e.code);
      _pressedAt.remove(e.code);
      _firedThisHold.removeWhere((b) => b.codes.contains(e.code));
    }
    return null;
  }

  /// Must be called periodically (the input loop already polls with a
  /// timeout). Returns a long-press binding whose threshold has just elapsed.
  Binding? feedTick() {
    final now = _now();
    for (final b in bindings) {
      if (b.kind != BindingKind.longPress) continue;
      if (_firedThisHold.contains(b)) continue;
      final code = b.codes.single;
      final since = _pressedAt[code];
      if (since != null && now - since >= b.longPress.inMilliseconds) {
        _firedThisHold.add(b);
        return b;
      }
    }
    return null;
  }

  void reset() {
    _pressed.clear();
    _pressedAt.clear();
    _firedThisHold.clear();
  }
}

/// Captures the next gesture for the UI "press the button to assign" flow
/// (§7 mode apprentissage). It watches presses/releases and yields a [Binding]
/// once a stable gesture is observed.
class BindingLearner {
  BindingLearner({int Function()? nowMs}) : _now = nowMs ?? _defaultClock;

  final int Function() _now;
  final Set<int> _held = {};
  int? _firstDownAt;
  bool _done = false;

  static int _defaultClock() => DateTime.now().millisecondsSinceEpoch;

  /// Feeds an event. Returns a learned [Binding] once the user releases all
  /// keys, or null while still capturing.
  ///
  ///  * A single key held briefly → simple.
  ///  * Two or more keys held at the same time → combo.
  ///  * A single key held past 600 ms before release → longPress.
  Binding? feed(InputEvent e) {
    if (_done || !e.isKey) return null;

    if (e.isPress) {
      _held.add(e.code);
      _firstDownAt ??= _now();
      return null;
    }

    if (e.isRelease) {
      // Capture on the first release, using the peak simultaneous set.
      if (_held.isEmpty) return null;
      final codes = _held.toList()..sort();
      final heldMs = _now() - (_firstDownAt ?? _now());
      _done = true;

      if (codes.length >= 2) {
        return Binding(kind: BindingKind.combo, codes: codes);
      }
      if (heldMs >= 600) {
        return Binding(
          kind: BindingKind.longPress,
          codes: codes,
          longPress: const Duration(milliseconds: 600),
        );
      }
      return Binding(kind: BindingKind.simple, codes: codes);
    }
    return null;
  }

  bool get isComplete => _done;
}
