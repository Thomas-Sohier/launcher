// The Guide and quick menu operations. This owns what covers the application
// ([OverlayMode]); the session, its state transitions and its end stay with
// [AppController], reached through [OverlayHost].

import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/guide_input_coordinator.dart';
import 'package:switch_launcher/src/lifecycle/launch_state.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_events.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_snapshot.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/lifecycle/overlay_mode.dart';
import 'package:switch_launcher/src/lifecycle/pause_controller.dart';
import 'package:switch_launcher/src/lifecycle/ports/compositor_port.dart';
import 'package:switch_launcher/src/lifecycle/ports/guide_window_port.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// What the overlay operations need from the owner of the session.
abstract interface class OverlayHost {
  AppInstance? get activeSession;
  bool get isDisposed;

  /// False when the pause failed: the session is then already torn down.
  Future<bool> pause(
    AppInstance inst, {
    required String context,
    required bool keepOnScreen,
  });

  /// Ends the session after a failure.
  Future<void> fail(AppInstance inst, LifecycleErrorKind kind, String reason);
}

class OverlayCoordinator {
  OverlayCoordinator({
    required OverlayHost host,
    required CompositorPort compositor,
    required ProcessPort process,
    required GuideWindowPort? guideWindow,
    required GuideInputCoordinator input,
    required PauseController pauser,
    required LaunchState launch,
    required LifecycleEvents events,
    required void Function(
      LifecycleErrorKind kind,
      Object detail, [
      AppInstance? inst,
    ])
    onReport,
  }) : _host = host,
       _compositor = compositor,
       _process = process,
       _guideWindow = guideWindow,
       _input = input,
       _pauser = pauser,
       _launch = launch,
       _events = events,
       _report = onReport;

  final OverlayHost _host;
  final CompositorPort _compositor;
  final ProcessPort _process;
  final GuideWindowPort? _guideWindow;
  final GuideInputCoordinator _input;
  final PauseController _pauser;
  final LaunchState _launch;
  final LifecycleEvents _events;
  final void Function(
    LifecycleErrorKind kind,
    Object detail, [
    AppInstance? inst,
  ])
  _report;

  OverlayMode _overlay = const OverlayNone();

  GuideSessionState get guideState => _overlay.guideState;
  bool get guideIsOpen => guideState == GuideSessionState.open;
  bool get guideSessionActive =>
      guideState == GuideSessionState.open ||
      guideState == GuideSessionState.retained;
  bool get quickMenuOpen => _overlay.quickMenuOpen;

  // --- What the controller changes itself ----------------------------------
  // All synchronous: the controller checks the session and acts on it in the
  // same turn.

  /// The Guide button takes over from an open quick menu.
  void handOver() => _overlay = _overlay.handOver();

  /// A close has hidden the window: nothing of the quick menu is left.
  void noteWindowHidden() => _overlay = _overlay.windowTaken();

  /// A close went through: the Guide is gone with the session.
  void closeGuide(AppInstance inst) {
    _overlay = _overlay.withGuide(GuideSessionState.closed);
    _publishGuideState(inst);
  }

  /// The session is forgotten.
  void reset() => _overlay = const OverlayNone();

  /// Opens the Guide surface only after exclusive input has been acknowledged.
  /// The operation is single-flight, so a held Guide button cannot open two
  /// sessions or let a late native response affect a new one.
  Future<void> openGuideMenu() => _input.runSingleFlight(() async {
    if (_quickMenuOpening != null) await settleQuickMenu();
    if (_host.isDisposed) return;
    final inst = _host.activeSession;
    if (inst == null ||
        (inst.state != LifecycleState.running &&
            inst.state != LifecycleState.paused)) {
      return;
    }
    if (guideIsOpen) return;
    final opening = Stopwatch()..start();
    await _openGuideMenu(inst);
    Log.guide.info(
      'Guide menu ${guideState.name} after ${opening.elapsedMilliseconds} ms',
    );
  });

  Future<void> _openGuideMenu(AppInstance inst) async {
    _launch.dropVeil();
    _overlay = _overlay.withGuide(GuideSessionState.acquiring);
    _publishGuideState(inst);
    if (!await _input.acquire()) {
      _report(
        LifecycleErrorKind.guideUnavailable,
        'input isolation not acquired',
        inst,
      );
      await _abandonQuickWindow();
      if (!_isActive(inst)) return;
      _overlay = _overlay.withGuide(GuideSessionState.error);
      _publishGuideState(inst);
      _events.signal(ControllerSignal.error);
      return;
    }
    if (!_isActive(inst)) {
      await _input.release();
      return;
    }

    // From the home, the menu stays on the home.
    final above =
        inst.inFront && (await _guideWindow?.drawsAboveApplication() ?? false);
    if (!_isActive(inst)) {
      await _input.release();
      return;
    }
    final wasRunning = inst.state == LifecycleState.running;
    if (wasRunning && inst.isPausable) {
      if (!await _host.pause(inst, context: 'Guide', keepOnScreen: above)) {
        return;
      }
    } else if (!above && inst.entry.launchSpec.profile != AppProfile.realtime) {
      // A realtime client must remain on its current workspace: the
      // layer-shell surface is what puts Guide above it without switching
      // away from the fullscreen stream. Paused/background local sessions
      // still return to the launcher workspace before showing the menu.
      try {
        await _compositor.showLauncher();
        inst.inFront = false;
      } catch (error) {
        await _restoreInputAfterGuideFailure(
          inst,
          reason: 'could not return to launcher: $error',
        );
        return;
      }
    }

    if (!_isActive(inst)) {
      await _input.release();
      return;
    }
    // Showing is deliberately after acquisition and pause/focus. The native
    // adapter may fall back to the main Flutter view when layer-shell is not
    // available; it must not make the menu interactive before this point.
    try {
      await _guideWindow?.show();
      if (above && _guideWindow?.visible == false && _isActive(inst)) {
        // The menu is in the launcher after all: it has to be seen.
        await _compositor.showLauncher();
        inst.inFront = false;
      }
    } catch (error) {
      await _restoreInputAfterGuideFailure(
        inst,
        reason: 'could not show Guide menu: $error',
      );
      return;
    }
    if (!_isActive(inst)) {
      // No hide here: the teardown asked for one after the show() above.
      await _input.release();
      return;
    }
    // The window is the Guide's from here.
    _overlay = const OverlayGuide(GuideSessionState.open);
    _publishGuideState(inst);
    Log.guide.info('Guide menu open over "${inst.id}" (${inst.state.name})');
    _events.signal(ControllerSignal.guideMenu);
  }

  /// Leaves the menu visible state but deliberately keeps the session and its
  /// input grab. Guide can open it again; no remote session is stopped here.
  Future<void> retainSessionAtLauncher() => _input.runAfterCurrent(() async {
    if (_quickMenuOpening != null) await settleQuickMenu();
    if (_host.isDisposed) return;
    final inst = _host.activeSession;
    if (inst == null || inst.state.isTransitioning) return;
    await _retainSessionAtLauncher(inst);
  });

  Future<void> _retainSessionAtLauncher(AppInstance inst) async {
    Log.guide.info('retaining "${inst.id}" at the launcher (no menu)');
    if (!await _input.acquire()) {
      _report(
        LifecycleErrorKind.retainFailed,
        'input isolation not acquired',
        inst,
      );
      await _abandonQuickWindow();
      if (!_isActive(inst)) return;
      _overlay = _overlay.withGuide(GuideSessionState.error);
      _publishGuideState(inst);
      _events.signal(ControllerSignal.error);
      return;
    }
    try {
      _overlay = _overlay.windowTaken();
      await _guideWindow?.hide();
      if (!_isActive(inst)) {
        await _input.release();
        return;
      }
      await _compositor.showLauncher();
      inst.inFront = false;
      if (!_isActive(inst)) {
        await _input.release();
        return;
      }
      _overlay = _overlay.withGuide(GuideSessionState.retained);
      Log.guide.info('session "${inst.id}" retained at the launcher');
      _publishGuideState(inst);
      _events.signal(ControllerSignal.home);
    } catch (error) {
      if (!_isActive(inst)) {
        Log.guide.warning(
          'retaining "${inst.id}" failed after its end: $error',
        );
        await _releaseOrReport();
        return;
      }
      // Still in front of the player: give it the input back, or leave them a
      // menu. A paused one keeps the grab, as a retained session does.
      if (inst.state == LifecycleState.running) {
        if (!await _releaseOrReport()) {
          if (_isActive(inst)) {
            _report(LifecycleErrorKind.retainFailed, error, inst);
          }
          await _showGuideMenuAgain(inst);
          return;
        }
        if (!_isActive(inst)) return;
      }
      _overlay = _overlay.withGuide(GuideSessionState.error);
      _publishGuideState(inst);
      _report(LifecycleErrorKind.retainFailed, error, inst);
      _events.signal(ControllerSignal.error);
    }
  }

  // --- Quick menu (no pause) -----------------------------------------------

  Future<void> _hideQuickWindow() async {
    if (!_overlay.quickWindowUp) return;
    _overlay = _overlay.windowTaken();
    try {
      await _guideWindow?.hide();
    } catch (error) {
      _report(LifecycleErrorKind.quickMenuStuck, error);
    }
  }

  /// A takeover without the grab: hide the quick menu's window, then give the
  /// input back to the application.
  Future<void> _abandonQuickWindow() async {
    if (!_overlay.quickWindowUp) return;
    await _hideQuickWindow();
    await _releaseOrReport();
  }

  /// False when the grab may still be held.
  Future<bool> _releaseOrReport() async {
    try {
      return await _input.release();
    } catch (error) {
      _report(LifecycleErrorKind.inputStuck, error);
      return false;
    }
  }

  /// Opens the quick menu above the running application. Unlike the Guide it
  /// never sends SIGSTOP and leaves the compositor focus alone: only the input
  /// is isolated and the Guide window shown. False when it cannot open.
  Future<bool> openQuickMenu() async {
    final inst = _host.activeSession;
    if (inst == null ||
        inst.state != LifecycleState.running ||
        _input.busy ||
        guideState != GuideSessionState.closed ||
        quickMenuOpen ||
        _quickMenuOpening != null) {
      return false;
    }
    final opening = _openQuickMenu(inst);
    _quickMenuOpening = opening;
    try {
      return await opening;
    } finally {
      _quickMenuOpening = null;
    }
  }

  /// The opening in flight. It is not a Guide operation, so that a Guide press
  /// is not dropped: the Guide waits for it, then takes over.
  Future<bool>? _quickMenuOpening;

  Future<void> settleQuickMenu() async {
    try {
      await _quickMenuOpening;
    } catch (error) {
      Log.quickMenu.warning('quick menu opening failed: $error');
    }
  }

  Future<bool> _openQuickMenu(AppInstance inst) async {
    // The Guide took over meanwhile: it owns the window and the input.
    bool guideTookOver() =>
        _input.busy || guideState != GuideSessionState.closed;
    bool sessionGone() =>
        _host.isDisposed ||
        !_isActive(inst) ||
        inst.state != LifecycleState.running;

    final opening = Stopwatch()..start();
    Log.quickMenu.info('quick menu requested over "${inst.id}"');
    if (!await _input.acquire()) {
      if (!guideTookOver()) {
        _report(
          LifecycleErrorKind.quickMenuUnavailable,
          'input isolation not acquired',
          inst,
        );
      }
      return false;
    }
    var shown = false;
    Object? showError;
    if (!sessionGone() && !guideTookOver()) {
      try {
        await _guideWindow?.show();
        shown = true;
        _overlay = _overlay.windowShown();
      } catch (error) {
        showError = error;
      }
    }
    // Checked first: a Guide waiting on a gone session will not use the grab.
    if (sessionGone()) {
      if (shown) await _hideQuickWindow();
      await _input.release();
      return false;
    }
    if (guideTookOver()) return false;
    if (showError != null) {
      _report(LifecycleErrorKind.quickMenuUnavailable, showError, inst);
      await _input.release();
      return false;
    }
    _overlay = const OverlayQuickMenu();
    _launch.dropVeil();
    _events.state(inst.state);
    Log.quickMenu.info(
      'quick menu open after ${opening.elapsedMilliseconds} ms',
    );
    return true;
  }

  Future<void> closeQuickMenu() async {
    if (!quickMenuOpen) return;
    Log.quickMenu.info('quick menu closing');
    _overlay = _overlay.windowTaken();
    try {
      await _guideWindow?.hide();
    } catch (error) {
      _report(LifecycleErrorKind.quickMenuStuck, error);
    }
    if (guideState == GuideSessionState.closed) {
      await _input.release();
    }
  }

  // --- Return to the session (§6.8) ----------------------------------------

  /// Returns focus to the application and releases input only after all Guide
  /// buttons/axes are neutral. For realtime clients this never sends SIGCONT
  /// (and, importantly, never sends SIGSTOP in the first place).
  Future<void> returnToSession() => _input.runAfterCurrent(() async {
    final inst = _host.activeSession;
    if (inst == null ||
        (inst.state != LifecycleState.paused &&
            !(inst.state == LifecycleState.running && guideSessionActive))) {
      return;
    }
    await _returnToSession(inst);
  });

  Future<void> _returnToSession(AppInstance inst) async {
    Log.guide.info('returning to "${inst.id}" (${inst.state.name})');
    final returning = Stopwatch()..start();
    _overlay = _overlay.withGuide(GuideSessionState.returning);
    _publishGuideState(inst);
    try {
      await _guideWindow?.hide();
      if (!_isActive(inst)) {
        await _input.release();
        return;
      }
      final resumed = await _pauser.resume(inst);
      // An exit teardown may still be running: do not fail the session again.
      if (!_isActive(inst)) {
        await _releaseOrReport();
        return;
      }
      switch (resumed) {
        case ResumeSucceeded():
          break;
        case ResumeSessionGone():
          await _input.release();
          return;
        case ResumeSessionLost(:final error):
          Log.lifecycle.warning('could not return to "${inst.id}": $error');
          await _failReturn(inst, error);
          return;
        case ResumePresentationFailed(:final error):
          Log.lifecycle.warning('could not return to "${inst.id}": $error');
          await _reopenGuideMenu(inst, error);
          return;
      }
      if (!await _input.release()) {
        // The worker keeps its grab after a release timeout. Leave the menu
        // actionable rather than pretending the application can receive input.
        await _showGuideMenuAgain(inst);
        return;
      }
      if (!_isActive(inst)) return;
      _overlay = _overlay.withGuide(GuideSessionState.closed);
      _publishGuideState(inst);
      Log.guide.info(
        'back in "${inst.id}" (${inst.state.name}) after ${returning.elapsedMilliseconds} ms',
      );
      _events.signal(ControllerSignal.home);
    } catch (error) {
      if (!_isActive(inst)) {
        try {
          await _input.release();
        } catch (error) {
          Log.lifecycle.warning('input not released', error);
        }
        return;
      }
      Log.lifecycle.warning('could not return to "${inst.id}": $error');
      bool processAlive;
      try {
        processAlive = _process.isAlive(inst.scope);
      } catch (_) {
        processAlive = false;
      }
      if (!processAlive) {
        await _failReturn(inst, error);
      } else {
        await _reopenGuideMenu(inst, error);
      }
    }
  }

  Future<void> _failReturn(AppInstance inst, Object error) => _host.fail(
    inst,
    LifecycleErrorKind.returnFailed,
    'application could not be restored safely: $error',
  );

  /// The process is healthy: keep the grab and the menu rather than killing
  /// it because focus or presentation failed.
  Future<void> _reopenGuideMenu(AppInstance inst, Object error) async {
    _report(LifecycleErrorKind.returnFailed, error, inst);
    await _showGuideMenuAgain(inst);
  }

  Future<void> _showGuideMenuAgain(AppInstance inst) async {
    if (!_isActive(inst)) {
      await _releaseOrReport();
      return;
    }
    _overlay = _overlay.withGuide(GuideSessionState.open);
    _publishGuideState(inst);
    try {
      await _guideWindow?.show();
    } catch (error) {
      Log.guide.warning('Guide menu window not shown again', error);
    }
    if (!_isActive(inst)) {
      await _hideStaleWindow();
      await _releaseOrReport();
      return;
    }
    _events.signal(ControllerSignal.guideMenu);
  }

  /// The session ended while its menu was being shown.
  Future<void> _hideStaleWindow() async {
    try {
      await _guideWindow?.hide();
    } catch (error) {
      Log.guide.warning('could not hide the menu of an ended session: $error');
    }
  }

  // --- Guide hand-off helpers ----------------------------------------------

  Future<void> _restoreInputAfterGuideFailure(
    AppInstance inst, {
    String? reason,
  }) async {
    if (reason != null) {
      _report(LifecycleErrorKind.guideUnavailable, reason, inst);
    }
    // A presentation error is not an application error. Try to restore the
    // previous foreground state, but keep a paused app if releasing the grab
    // is not acknowledged: that is safer than a running app with lost input.
    if (!_isActive(inst)) {
      await _releaseOrReport();
      return;
    }
    if (inst.state == LifecycleState.paused) {
      switch (await _pauser.resume(inst)) {
        case ResumeSucceeded():
          break;
        case ResumeSessionGone():
          await _releaseOrReport();
          return;
        case ResumeSessionLost(:final error) ||
            ResumePresentationFailed(:final error):
          Log.lifecycle.warning('could not restore after Guide error: $error');
          await _host.fail(
            inst,
            LifecycleErrorKind.returnFailed,
            'application could not be restored safely',
          );
          return;
      }
    }
    if (inst.state == LifecycleState.running) {
      await _hideQuickWindow();
      await _releaseOrReport();
      if (!_isActive(inst)) return;
    }
    _overlay = _overlay.withGuide(GuideSessionState.error);
    _publishGuideState(inst);
    _events.signal(ControllerSignal.error);
  }

  /// False as soon as the session ends: its teardown keeps it registered for a
  /// while, already stopped or failed.
  bool _isActive(AppInstance inst) =>
      identical(_host.activeSession, inst) && !inst.state.isTerminal;

  void _publishGuideState(AppInstance inst) => _events.state(inst.state);
}
