// Blanks the screen of an idle launcher: dims [dimLead] before the deadline,
// then switches the screens off. The machine never sleeps.
//
// One timer, rearmed from the last activity: an event (a stick sends many)
// only writes a timestamp. Whatever goes wrong, the screen ends up on and the
// brightness back to what the player set.

import 'dart:async';

import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/idle/application/screen_power_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

typedef BlankerTimer = Timer Function(Duration, void Function());

/// Where the idle blanking stands. The deadline runs from the last activity
/// through [_Awake], [_Dimmed], then [_Off].
sealed class _Stage {
  const _Stage();
}

final class _Awake extends _Stage {
  const _Awake();
}

final class _Dimmed extends _Stage {
  const _Dimmed();
}

final class _Off extends _Stage {
  const _Off({required this.since, this.sleepAsked = false});

  final Duration since;

  /// The machine was asked to sleep: once per time off.
  final bool sleepAsked;
}

class ScreenBlanker {
  ScreenBlanker({
    required ScreenPowerPort screen,
    required Future<double?> Function() readBrightness,
    required Future<void> Function(double) writeBrightness,
    Future<void> Function()? onSleep,
    bool Function()? isOnBattery,
    Duration Function()? monotonic,
    BlankerTimer? timer,
  }) : _screen = screen,
       _read = readBrightness,
       _write = writeBrightness,
       _onSleep = onSleep,
       _isOnBattery = isOnBattery,
       _now = monotonic ?? _stopwatch,
       _timerFactory = timer ?? Timer.new {
    _resumeSub = _screen.onResume.listen(
      (_) => _onResume(),
      onError: (Object e) => Log.app.warning('screen: resume not watched', e),
    );
  }

  /// How long the screen stays dimmed before it goes off.
  static const dimLead = Duration(seconds: 30);

  /// Fraction of the player's brightness while dimmed.
  static const dimFactor = 0.3;

  /// The same press can arrive by two paths (activity, key, pointer hover
  /// then click): all of them within this delay of the wake are swallowed.
  static const wakeGrace = Duration(milliseconds: 250);

  /// The power press that resumes the machine can follow the resume signal.
  static const resumeGuard = Duration(seconds: 5);

  static final Stopwatch _clock = Stopwatch()..start();
  static Duration _stopwatch() => _clock.elapsed;

  final ScreenPowerPort _screen;
  final Future<double?> Function() _read;
  final Future<void> Function(double) _write;
  final Future<void> Function()? _onSleep;
  final bool Function()? _isOnBattery;
  final Duration Function() _now;
  final BlankerTimer _timerFactory;

  StreamSubscription<void>? _resumeSub;
  Timer? _timer;
  _Stage _stage = const _Awake();
  Duration? _delay;
  Duration? _sleepDelay;
  bool _atHome = true;
  Duration _last = Duration.zero;

  // Short input filters opened by a wake: they run out on their own, whatever
  // the stage becomes meanwhile.
  Duration? _wokeAt;
  Duration? _resumedAt;

  /// Keys whose press woke the screen: their release is swallowed too.
  final Set<Object> _swallowed = {};

  /// A switch-on failed: the next activity tries again. Not part of the
  /// stage: the screen may stay dark while the deadline runs again.
  bool _stuckOff = false;

  Future<void> _screenQueue = Future.value();
  Future<void> _lightQueue = Future.value();

  /// The brightness to give back: the player's and the one dimming applied.
  /// Not part of the stage: it is read and cleared on [_lightQueue], after the
  /// stage has moved on.
  ({double player, double applied})? _dimming;
  Future<void>? _restoring;
  Future<void>? _disposal;

  bool get _enabled =>
      _disposal == null && _screen.isSupported && _delay != null && _atHome;

  /// Pending restoration of the brightness, to await before reading or
  /// writing it; null when none is running.
  Future<void>? get restoring => _restoring;

  /// True while a new input must not reach the interface.
  bool get swallowing => _stage is _Off || _within(_wokeAt, wakeGrace);

  bool _within(Duration? since, Duration span) =>
      since != null && _now() - since < span;

  /// Null: never.
  void setDelay(Duration? delay) {
    if (delay == _delay) return;
    _delay = delay;
    _restart();
  }

  /// Optional delay after screen-off before putting the machine to sleep
  /// (battery only). Null: never.
  void setSleepDelay(Duration? delay) {
    if (delay == _sleepDelay) return;
    _sleepDelay = delay;
    if (_stage is _Off) _arm();
  }

  /// False while an application is in the foreground or starting.
  void setAtHome({required bool atHome}) {
    if (atHome == _atHome) return;
    _atHome = atHome;
    _restart();
  }

  void _restart() {
    _last = _now();
    _wake();
    _arm();
  }

  /// Any sign of the player.
  void activity() {
    if (_disposal != null) return;
    _last = _now();
    if (_stage is! _Awake) {
      _wake();
      _arm();
      return;
    }
    if (_stuckOff) _switch(on: true);
    // No timer after a failed switch-off: one try per idle period.
    if (_timer == null) _arm();
  }

  /// A key or button went down; true: it only woke the screen, drop it.
  bool press(Object key) {
    activity();
    final swallow =
        swallowing || (key == NavKey.power && _within(_resumedAt, resumeGuard));
    swallow ? _swallowed.add(key) : _swallowed.remove(key);
    return swallow;
  }

  /// Auto-repeat of a held key.
  bool repeat(Object key) {
    activity();
    return swallowing || _swallowed.contains(key);
  }

  bool release(Object key) {
    activity();
    return _swallowed.remove(key);
  }

  void _arm() {
    _timer?.cancel();
    _timer = null;
    if (!_enabled) return;
    final Duration at;
    switch (_stage) {
      case _Awake() || _Dimmed():
        at = _deadline;
      case _Off(:final since, sleepAsked: false)
          when _sleepDelay != null && _onSleep != null:
        at = since + _sleepDelay!;
      case _Off():
        return;
    }
    final wait = at - _now();
    _timer = _timerFactory(wait.isNegative ? Duration.zero : wait, _tick);
  }

  /// When the screen dims, or goes off once dimmed.
  Duration get _deadline =>
      _last + _delay! - (_stage is _Awake ? dimLead : Duration.zero);

  void _tick() {
    _timer = null;
    if (!_enabled) return;
    switch (_stage) {
      case _Awake() when _now() >= _deadline:
        _stage = const _Dimmed();
        _dim();
      case _Dimmed() when _now() >= _deadline:
        _stage = _Off(since: _now());
        Log.app.info('screen: off (idle)');
        _switch(on: false);
      case _Awake() || _Dimmed():
        break;
      case _Off(:final since, :final sleepAsked):
        // Nothing rearms from here: one look at the sleep delay.
        if (!sleepAsked &&
            _sleepDelay != null &&
            _onSleep != null &&
            _now() >= since + _sleepDelay! &&
            (_isOnBattery?.call() ?? true)) {
          _stage = _Off(since: since, sleepAsked: true);
          Log.app.info('screen: auto-sleep (idle on battery)');
          unawaited(_triggerSleep());
        }
        return;
    }
    _arm();
  }

  Future<void> _triggerSleep() async {
    try {
      await _onSleep?.call();
    } on Object catch (e) {
      Log.app.warning('screen: auto-sleep failed', e);
    }
  }

  void _wake() {
    switch (_stage) {
      case _Awake():
        return;
      case _Dimmed():
        _stage = const _Awake();
      case _Off():
        _stage = const _Awake();
        _wokeAt = _now();
        Log.app.info('screen: on');
        _switch(on: true);
    }
    _restore();
  }

  void _onResume() {
    if (_disposal != null) return;
    if (_stage is _Off) _resumedAt = _now();
    _last = _now();
    _stage = const _Awake();
    _switch(on: true);
    _restore();
    _arm();
  }

  /// Switches are serialised: a quick off then on must end on.
  void _switch({required bool on}) {
    if (on) _stuckOff = false;
    _screenQueue = _screenQueue.then((_) async {
      // Woken before the command ran.
      if (!on && _stage is! _Off) return;
      try {
        await _screen.setOn(on: on);
      } on Object catch (e) {
        Log.app.warning('screen: switch ${on ? 'on' : 'off'} failed', e);
        if (on) {
          _stuckOff = true;
        } else {
          await _abandon();
        }
      }
    });
  }

  /// A failed switch-off may have darkened one screen: everything back, and
  /// no new attempt before the next activity.
  Future<void> _abandon() async {
    try {
      await _screen.setOn(on: true);
    } on Object catch (e) {
      Log.app.warning('screen: switch on failed', e);
      _stuckOff = true;
    }
    if (_stage is! _Off) return;
    _stage = const _Awake();
    _timer?.cancel();
    _timer = null;
    _restore();
  }

  void _dim() {
    _lightQueue = _lightQueue.then((_) async {
      if (_stage is _Awake) return;
      try {
        final before = await _read();
        if (before == null || _stage is _Awake) return;
        final target = before * dimFactor;
        _dimming = (player: before, applied: target);
        await _write(target);
        // What the hardware kept, to recognise a change made meanwhile.
        _dimming = (player: before, applied: await _read() ?? target);
      } on Object catch (e) {
        Log.app.warning('screen: dimming unavailable', e);
      }
    });
  }

  void _restore() {
    final done = _lightQueue.then((_) async {
      final dimming = _dimming;
      if (dimming == null) return;
      _dimming = null;
      try {
        final current = await _read();
        // Changed by the player meanwhile: theirs wins.
        if (current != null && (current - dimming.applied).abs() > 0.005) {
          return;
        }
        await _write(dimming.player);
      } on Object catch (e) {
        Log.app.warning('screen: brightness not restored', e);
      }
    });
    _lightQueue = done;
    _restoring = done;
    unawaited(
      done.whenComplete(() {
        if (identical(_restoring, done)) _restoring = null;
      }),
    );
  }

  /// Leaves the screen on and the brightness restored. Idempotent.
  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() async {
    _timer?.cancel();
    _timer = null;
    final dark = _stage is _Off || _stuckOff;
    _stage = const _Awake();
    if (dark) _switch(on: true);
    _restore();
    // Not awaited: the port's dispose closes the source anyway.
    unawaited(_resumeSub?.cancel());
    await Future.wait([_screenQueue, _lightQueue]);
    await _screen.dispose();
  }
}
