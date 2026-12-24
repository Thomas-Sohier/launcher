// The one place that says which screens must be on, and writes it.
//
// Two independent causes switch screens off: idle blanking (every screen) and
// Smart Dock (the built-in panel). Neither switches a screen itself, so waking
// while docked leaves the panel off, and undocking while blanked lights
// nothing.

import 'dart:async';

import 'package:switch_launcher/src/features/idle/application/screen_power_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// What the last write left a screen in; unknown before the first one and once
/// a write failed.
enum _Panel { on, off, unknown }

class ScreenArbiter {
  /// Writes at once: an earlier run killed before closing may have left a
  /// screen off.
  ScreenArbiter(this._port) {
    unawaited(_apply());
  }

  final ScreenPowerPort _port;

  // The two causes.
  bool _blanked = false;
  bool _internalCut = false;

  final Map<ScreenPanel, _Panel> _panels = {
    for (final panel in ScreenPanel.values) panel: _Panel.unknown,
  };

  /// A switch-on failed and [retry] has not tried again since.
  bool _onFailed = false;

  /// Writes are serialised, and each reads the causes as they are by then.
  Future<void> _queue = Future.value();
  Future<void>? _closing;

  bool get isSupported => _port.isSupported;

  /// The machine woke from sleep.
  Stream<void> get onResume => _port.onResume;

  /// Idle blanking started or ended. False: a screen could not be switched.
  Future<bool> setBlanked({required bool blanked}) {
    if (_closing == null) _blanked = blanked;
    return _apply();
  }

  /// Smart Dock wants the built-in panel off, or no longer does.
  Future<bool> setInternalCut({required bool cut}) {
    if (_closing == null) _internalCut = cut;
    return _apply();
  }

  /// Back from sleep, which ends blanking. Every screen is written again: the
  /// machine may not have kept what was last asked.
  Future<bool> resume() {
    _blanked = false;
    return _apply(all: true);
  }

  /// Tries a failed switch-on again; does nothing otherwise, so it can be
  /// called on every input.
  void retry() {
    if (!_onFailed) return;
    _onFailed = false;
    unawaited(_apply());
  }

  /// Leaves every screen on, for good, then releases the port. Idempotent.
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _blanked = false;
    _internalCut = false;
    await _apply();
    await _port.dispose();
  }

  bool _wantedOn(ScreenPanel panel) => switch (panel) {
    ScreenPanel.internal => !_blanked && !_internalCut,
    ScreenPanel.external => !_blanked,
  };

  /// Writes the screens that differ from what is wanted, every one of them
  /// with [all]. One failing does not stop the others.
  Future<bool> _apply({bool all = false}) {
    final done = _queue.then((_) async {
      if (!_port.isSupported) return true;
      var succeeded = true;
      for (final panel in ScreenPanel.values) {
        final on = _wantedOn(panel);
        final target = on ? _Panel.on : _Panel.off;
        if (!all && _panels[panel] == target) continue;
        try {
          await _port.setOn(panel, on: on);
          _panels[panel] = target;
        } on Object catch (e) {
          Log.app.warning(
            'screen: switch ${panel.name} ${on ? 'on' : 'off'} failed',
            e,
          );
          _panels[panel] = _Panel.unknown;
          if (on) _onFailed = true;
          succeeded = false;
        }
      }
      return succeeded;
    });
    _queue = done;
    return done;
  }
}
