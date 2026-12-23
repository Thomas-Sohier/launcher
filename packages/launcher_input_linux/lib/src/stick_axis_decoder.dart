// Pure-Dart EV_ABS axis decoder for Linux gamepads.
//
// Tracks D-pad hats, left-stick axes and right-stick vertical axis per device
// path, normalizes stick values from each device's reported hardware range into
// [-1.0, 1.0], applies enter/release hysteresis to avoid chatter around the
// threshold, and applies axis dominance so a diagonal deflection does not
// accidentally trigger a secondary axis.

import 'package:launcher_input/launcher_input.dart';

/// Linux `EV_ABS` axis codes decoded for UI navigation.
abstract final class NavAbsCode {
  static const int absX = 0x00; // Left stick horizontal
  static const int absY = 0x01; // Left stick vertical
  static const int absRy = 0x04; // Right stick vertical
  static const int absHat0x = 0x10; // D-pad hat horizontal
  static const int absHat0y = 0x11; // D-pad hat vertical
}

/// Hardware `(min, max)` bounds for a single absolute axis.
typedef AxisRange = ({int min, int max});

class _DeviceAxisState {
  int lastHatX = 0;
  int lastHatY = 0;
  int lastStickX = 0;
  int lastStickY = 0;
  int lastStickRy = 0;
  double normX = 0;
  double normY = 0;

  void reset() {
    lastHatX = 0;
    lastHatY = 0;
    lastStickX = 0;
    lastStickY = 0;
    lastStickRy = 0;
    normX = 0;
    normY = 0;
  }
}

class _DeviceAxisRanges {
  const _DeviceAxisRanges({
    this.x = StickAxisDecoder.defaultRange,
    this.y = StickAxisDecoder.defaultRange,
    this.ry = StickAxisDecoder.defaultRange,
  });

  final AxisRange x;
  final AxisRange y;
  final AxisRange ry;
}

/// Converts raw `EV_ABS` events into discrete [NavEvent] edges per device.
class StickAxisDecoder {
  StickAxisDecoder({
    this.engageThreshold = 0.55,
    this.releaseThreshold = 0.35,
    this.dominanceRatio = 1.5,
  })  : assert(engageThreshold > 0 && engageThreshold <= 1.0),
        assert(releaseThreshold >= 0 && releaseThreshold <= engageThreshold),
        assert(dominanceRatio >= 1.0);

  /// Fallback range when a device does not expose valid `EVIOCGABS` bounds.
  static const AxisRange defaultRange = (min: -32768, max: 32767);

  /// Normalized deflection required to enter a direction.
  final double engageThreshold;

  /// Normalized deflection below which an engaged direction releases.
  final double releaseThreshold;

  /// Ratio by which the perpendicular axis must exceed the candidate axis
  /// (while itself >= [engageThreshold]) to suppress initial engagement.
  final double dominanceRatio;

  final Map<String, _DeviceAxisState> _states = {};
  final Map<String, _DeviceAxisRanges> _ranges = {};

  /// Normalizes [raw] within `[min, max]` into `[-1.0, 1.0]`.
  static double normalize(int raw, {required int min, required int max}) {
    if (min >= max) return 0.0;
    final center = (min + max) / 2.0;
    final halfSpan = (max - min) / 2.0;
    return ((raw - center) / halfSpan).clamp(-1.0, 1.0);
  }

  /// Stores the hardware `(min, max)` ranges for [path].
  /// Invalid ranges (`min >= max`) fall back to [defaultRange].
  void configureDevice(
    String path, {
    AxisRange rangeX = defaultRange,
    AxisRange rangeY = defaultRange,
    AxisRange rangeRy = defaultRange,
  }) {
    _ranges[path] = _DeviceAxisRanges(
      x: rangeX.min < rangeX.max ? rangeX : defaultRange,
      y: rangeY.min < rangeY.max ? rangeY : defaultRange,
      ry: rangeRy.min < rangeRy.max ? rangeRy : defaultRange,
    );
  }

  /// Drops all state and configured ranges for a disconnected/closed device.
  void removeDevice(String path) {
    _states.remove(path);
    _ranges.remove(path);
  }

  /// Resets decoded axis positions for all devices while preserving hardware
  /// ranges (used across isolation hand-offs).
  void reset() {
    for (final state in _states.values) {
      state.reset();
    }
  }

  /// Clears all per-device state and ranges.
  void clear() {
    _states.clear();
    _ranges.clear();
  }

  /// Decodes an `EV_ABS` [event] from [path] into zero, one, or two [NavEvent]s.
  List<NavEvent> feed(String path, InputEvent event) {
    final state = _states.putIfAbsent(path, _DeviceAxisState.new);
    final ranges = _ranges[path] ?? const _DeviceAxisRanges();

    switch (event.code) {
      case NavAbsCode.absHat0x:
        final current = event.value.sign;
        final events = _diffDiscrete(
          current,
          state.lastHatX,
          NavKey.left,
          NavKey.right,
        );
        state.lastHatX = current;
        return events;
      case NavAbsCode.absHat0y:
        final current = event.value.sign;
        final events = _diffDiscrete(
          current,
          state.lastHatY,
          NavKey.up,
          NavKey.down,
        );
        state.lastHatY = current;
        return events;
      case NavAbsCode.absX:
        final norm =
            normalize(event.value, min: ranges.x.min, max: ranges.x.max);
        state.normX = norm;
        final current = _quantizeStick(
          norm: norm,
          other: state.normY,
          last: state.lastStickX,
        );
        if (current == state.lastStickX) return const [];
        final events = _diffDiscrete(
          current,
          state.lastStickX,
          NavKey.left,
          NavKey.right,
        );
        state.lastStickX = current;
        return events;
      case NavAbsCode.absY:
        final norm =
            normalize(event.value, min: ranges.y.min, max: ranges.y.max);
        state.normY = norm;
        final current = _quantizeStick(
          norm: norm,
          other: state.normX,
          last: state.lastStickY,
        );
        if (current == state.lastStickY) return const [];
        final events = _diffDiscrete(
          current,
          state.lastStickY,
          NavKey.up,
          NavKey.down,
        );
        state.lastStickY = current;
        return events;
      case NavAbsCode.absRy:
        final norm =
            normalize(event.value, min: ranges.ry.min, max: ranges.ry.max);
        final current = _quantizeStick(
          norm: norm,
          other: 0.0,
          last: state.lastStickRy,
        );
        if (current == state.lastStickRy) return const [];
        final events = _diffDiscrete(
          current,
          state.lastStickRy,
          NavKey.up,
          NavKey.down,
        );
        state.lastStickRy = current;
        return events;
      default:
        return const [];
    }
  }

  int _quantizeStick({
    required double norm,
    required double other,
    required int last,
  }) {
    if (last > 0) {
      if (norm >= releaseThreshold) return 1;
      return norm <= -engageThreshold ? -1 : 0;
    }
    if (last < 0) {
      if (norm <= -releaseThreshold) return -1;
      return norm >= engageThreshold ? 1 : 0;
    }
    final absNorm = norm.abs();
    final absOther = other.abs();
    if (absOther >= engageThreshold && absOther > absNorm * dominanceRatio) {
      return 0;
    }
    if (norm >= engageThreshold) return 1;
    if (norm <= -engageThreshold) return -1;
    return 0;
  }

  List<NavEvent> _diffDiscrete(int value, int last, NavKey neg, NavKey pos) {
    final events = <NavEvent>[];
    if (last < 0 && value >= 0) events.add(NavEvent(neg, pressed: false));
    if (last > 0 && value <= 0) events.add(NavEvent(pos, pressed: false));
    if (value < 0 && last >= 0) events.add(NavEvent(neg, pressed: true));
    if (value > 0 && last <= 0) events.add(NavEvent(pos, pressed: true));
    return events;
  }
}
