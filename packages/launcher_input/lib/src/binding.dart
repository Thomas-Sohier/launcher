// Layer 1 — binding model, detector and learning mode (Annexe B, `binding.dart`).
//
// A "binding" is the physical gesture that triggers the Guide action (§7).
// Three kinds are supported, because a single Guide button is risky when an
// app forwards inputs to something else (a remote host, a nested session):
//
//   * simple   — one key, on press.
//   * combo    — a set of keys held simultaneously (e.g. Start+Select).
//   * longPress— one key held for >= a threshold.
//
// The detector is fed the *decoded* EV_KEY events (press/release) and emits a
// single event per completed gesture. It is deliberately pure (no I/O, no
// timers of its own beyond a monotonic clock hook) so it is unit-testable.

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import 'gamepad_code.dart';
import 'input_event.dart';

enum BindingKind { simple, combo, longPress }

/// Horloge système strictement monotone pour éviter les dérives NTP/fuseaux horaires.
final Stopwatch _monotonicStopwatch = Stopwatch()..start();
int _defaultMonotonicClock() => _monotonicStopwatch.elapsedMilliseconds;

/// An immutable, serialisable binding definition (stored in config.toml).
@immutable
class Binding {
  Binding({
    required this.kind,
    required List<int> codes,
    this.longPress = const Duration(milliseconds: 600),
  }) : codes = List.unmodifiable(codes) {
    // Validation stricte des invariants
    if (codes.isEmpty) {
      throw ArgumentError.value(
          codes, 'codes', 'A binding must have at least one code.');
    }
    switch (kind) {
      case BindingKind.simple:
      case BindingKind.longPress:
        if (codes.length != 1) {
          throw ArgumentError(
              '$kind binding requires exactly 1 key code, got ${codes.length}');
        }
        break;
      case BindingKind.combo:
        if (codes.length < 2) {
          throw ArgumentError(
              'Combo binding requires at least 2 key codes, got ${codes.length}');
        }
        break;
    }
  }

  final BindingKind kind;

  /// Codes touches ordonnés et immuables.
  final List<int> codes;

  /// Seuil de maintien pour [BindingKind.longPress].
  final Duration longPress;

  /// Guide par défaut standard (Xbox/Playstation/Home button).
  static final Binding defaultGuide = Binding(
    kind: BindingKind.simple,
    codes: const [GamepadCode.btnMode],
  );

  /// Safer default for apps that read the Guide button: View + Menu maintenus ensemble (§7).
  static final Binding defaultStartSelect = Binding(
    kind: BindingKind.combo,
    codes: const [GamepadCode.btnSelect, GamepadCode.btnStart],
  );

  factory Binding.guideButton() => defaultGuide;
  factory Binding.startSelectCombo() => defaultStartSelect;

  /// Sérialisation compacte pour config.toml (`combo:0x13a+0x13b`, `long:0x13c@600`).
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

  /// Décode la chaîne de config avec parsing sécurisé.
  static Binding decode(String raw) {
    final s = raw.trim();
    if (s.isEmpty) throw const FormatException('Empty binding string');
    if (s == 'GAMEPAD_BTN_MODE') return Binding.guideButton();

    final colon = s.indexOf(':');
    if (colon < 0) {
      throw FormatException(
          'Invalid binding format (missing kind prefix): "$raw"');
    }

    final kindStr = s.substring(0, colon).trim();
    var rest = s.substring(colon + 1).trim();
    var ms = 600;

    if (kindStr == 'long') {
      final at = rest.indexOf('@');
      if (at >= 0) {
        ms = int.tryParse(rest.substring(at + 1).trim()) ?? 600;
        rest = rest.substring(0, at).trim();
      }
    }

    final codes = rest
        .split('+')
        .map((token) => token.trim())
        .where((token) => token.isNotEmpty)
        .map(_parseCode)
        .toList();

    if (codes.isEmpty) {
      throw FormatException('No key codes found in binding: "$raw"');
    }

    switch (kindStr) {
      case 'simple':
        return Binding(kind: BindingKind.simple, codes: [codes.first]);
      case 'combo':
        return Binding(kind: BindingKind.combo, codes: codes);
      case 'long':
        return Binding(
          kind: BindingKind.longPress,
          codes: [codes.first],
          longPress: Duration(milliseconds: ms),
        );
      default:
        throw FormatException('Unknown binding kind: "$kindStr"');
    }
  }

  static int _parseCode(String t) {
    final v = t.trim();
    final parsed = v.startsWith('0x') || v.startsWith('0X')
        ? int.tryParse(v.substring(2), radix: 16)
        : int.tryParse(v);
    if (parsed == null) {
      throw FormatException('Invalid button keycode: "$t"');
    }
    return parsed;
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
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Binding &&
          runtimeType == other.runtimeType &&
          kind == other.kind &&
          longPress == other.longPress &&
          const ListEquality<int>().equals(codes, other.codes);

  @override
  int get hashCode => Object.hash(kind, Object.hashAll(codes), longPress);

  @override
  String toString() => 'Binding(${encode()})';
}

/// Détecteur d'événements de touches basé sur une horloge monotone pure.
class BindingDetector {
  BindingDetector(List<Binding> initialBindings, {int Function()? nowMs})
      : _now = nowMs ?? _defaultMonotonicClock,
        bindings = List.unmodifiable(initialBindings);

  List<Binding> bindings;
  final int Function() _now;

  final Set<int> _pressed = {};
  final Map<int, int> _pressedAt = {};
  final Set<Binding> _firedThisHold = {};

  /// Met à jour les bindings dynamiquement (ex: après un apprentissage).
  void updateBindings(List<Binding> newBindings) {
    bindings = List.unmodifiable(newBindings);
    _firedThisHold.removeWhere((b) => !bindings.contains(b));
  }

  /// Traite un événement EV_KEY brut.
  Binding? feed(InputEvent e) {
    if (!e.isKey) return null;

    if (e.isPress) {
      final wasPressed = !_pressed.add(e.code);
      if (wasPressed) return null; // Autorepeat ignoré

      _pressedAt[e.code] = _now();

      for (var i = 0; i < bindings.length; i++) {
        final b = bindings[i];
        switch (b.kind) {
          case BindingKind.simple:
            // codes[0] au lieu de codes.single (évite les exceptions et checks inutiles)
            if (b.codes[0] == e.code) return b;
            break;
          case BindingKind.combo:
            if (b.codes.contains(e.code) && b.codes.every(_pressed.contains)) {
              if (_firedThisHold.add(b)) {
                return b;
              }
            }
            break;
          case BindingKind.longPress:
            break; // Pris en compte lors du tick
        }
      }
    } else if (e.isRelease) {
      _pressed.remove(e.code);
      _pressedAt.remove(e.code);
      _firedThisHold.removeWhere((b) => b.codes.contains(e.code));
    }
    return null;
  }

  /// Temps restant avant que [feedTick] puisse valider un appui long, null si
  /// aucun n'est en cours : la boucle d'événements peut dormir jusque-là.
  Duration? get untilTick {
    int? remaining;
    for (final b in bindings) {
      if (b.kind != BindingKind.longPress || _firedThisHold.contains(b)) {
        continue;
      }
      final since = _pressedAt[b.codes[0]];
      if (since == null) continue;
      final left = since + b.longPress.inMilliseconds - _now();
      if (remaining == null || left < remaining) remaining = left;
    }
    if (remaining == null) return null;
    return Duration(milliseconds: remaining < 0 ? 0 : remaining);
  }

  /// À appeler quand [untilTick] est écoulé : valide les appuis longs.
  Binding? feedTick() {
    if (_pressedAt.isEmpty) return null;
    final now = _now();

    for (var i = 0; i < bindings.length; i++) {
      final b = bindings[i];
      if (b.kind != BindingKind.longPress) continue;
      if (_firedThisHold.contains(b)) continue;

      final since = _pressedAt[b.codes[0]];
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

/// Capture l'assignation d'une touche ou d'un combo lors du mode apprentissage (§7).
class BindingLearner {
  BindingLearner({int Function()? nowMs})
      : _now = nowMs ?? _defaultMonotonicClock;

  final int Function() _now;
  final Set<int> _held = {};
  int? _firstDownAt;
  bool _done = false;

  /// Traite un événement pour apprendre le geste.
  /// Renvoie le [Binding] détecté au premier relâchement, ou null tant que la capture est en cours.
  Binding? feed(InputEvent e) {
    if (_done || !e.isKey) return null;

    if (e.isPress) {
      _held.add(e.code);
      _firstDownAt ??= _now();
      return null;
    }

    if (e.isRelease) {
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
          codes: [codes.first],
          longPress: const Duration(milliseconds: 600),
        );
      }
      return Binding(kind: BindingKind.simple, codes: [codes.first]);
    }
    return null;
  }

  void reset() {
    _held.clear();
    _firstDownAt = null;
    _done = false;
  }

  bool get isComplete => _done;
}
