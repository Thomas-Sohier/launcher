// Étapes de nettoyage d'une fin de session, une méthode par scénario. Chaque
// étape est gardée : un échec ne saute jamais la suivante. Les transitions
// d'état restent à [AppController].

import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/guide_input_coordinator.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';
import 'package:switch_launcher/src/lifecycle/ports/compositor_port.dart';
import 'package:switch_launcher/src/lifecycle/ports/guide_window_port.dart';
import 'package:switch_launcher/src/lifecycle/ports/paused_session_store.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class SessionCleanup {
  const SessionCleanup({
    required CompositorPort compositor,
    required ProcessPort process,
    required PausedSessionStore pausedStore,
    required GuideWindowPort? guideWindow,
    required GuideInputCoordinator input,
    required Duration Function() closeTimeout,
    required void Function(
      LifecycleErrorKind kind,
      Object detail, [
      AppInstance? inst,
    ])
    onReport,
  }) : _compositor = compositor,
       _process = process,
       _pausedStore = pausedStore,
       _guideWindow = guideWindow,
       _input = input,
       _closeTimeout = closeTimeout,
       _report = onReport;

  final CompositorPort _compositor;
  final ProcessPort _process;
  final PausedSessionStore _pausedStore;
  final GuideWindowPort? _guideWindow;
  final GuideInputCoordinator _input;
  final Duration Function() _closeTimeout;
  final void Function(
    LifecycleErrorKind kind,
    Object detail, [
    AppInstance? inst,
  ])
  _report;

  /// A launch that never reached the screen: only its process has to go.
  /// Nothing was recorded or grabbed for it, and its failure is already shown.
  Future<void> abortStartup(AppInstance inst) => _run(
    inst,
    terminate: true,
    clearRecord: false,
    hideGuide: false,
    releaseIsolation: false,
    reportFailures: false,
    terminateLabel: 'Could not terminate failed launch',
  );

  /// The application left by itself: nothing to terminate, and no message is
  /// on screen yet, so each failed step is reported.
  Future<void> onNaturalExit(AppInstance inst) => _run(
    inst,
    terminate: false,
    clearRecord: true,
    hideGuide: true,
    releaseIsolation: true,
    reportFailures: true,
    suffix: ' after exit',
  );

  /// The session is given up after a lifecycle failure. A cleanup step must
  /// not replace the message of that failure.
  ///
  /// Set [resumeBeforeTerminate] when the process may still be stopped by
  /// `SIGSTOP`, so `SIGTERM` is handled before `SIGKILL`.
  Future<void> failActive(
    AppInstance inst, {
    bool resumeBeforeTerminate = false,
  }) => _run(
    inst,
    resumeBeforeTerminate: resumeBeforeTerminate,
    terminate: true,
    clearRecord: true,
    hideGuide: true,
    releaseIsolation: true,
    reportFailures: false,
    suffix: ' after lifecycle failure',
  );

  /// Closes an active session on request. The caller has already hidden the
  /// Guide window (if open) and resumed a paused process so that a failed hide
  /// never kills a healthy app. The launcher is brought forward first so the
  /// closing transition screen is visible while the process exits. Returns the
  /// first cleanup failure, if any, without skipping the remaining steps.
  Future<String?> closeActive(AppInstance inst) => _run(
    inst,
    terminate: true,
    showLauncherFirst: true,
    clearRecord: true,
    hideGuide: false,
    releaseIsolation: true,
    reportFailures: false,
    terminateLabel: 'could not close application',
  );

  /// The launcher always takes the screen back. A controller left grabbed is
  /// reported even without [reportFailures].
  Future<String?> _run(
    AppInstance inst, {
    bool resumeBeforeTerminate = false,
    bool showLauncherFirst = false,
    required bool terminate,
    required bool clearRecord,
    required bool hideGuide,
    required bool releaseIsolation,
    required bool reportFailures,
    String suffix = '',
    String terminateLabel = 'Could not terminate application',
  }) async {
    // Only a session that ends without an error reports its cleanup failures,
    // hence the signal named here.
    Log.lifecycle.info(
      'teardown "${inst.id}": resume=$resumeBeforeTerminate '
      'terminate=$terminate hideGuide=$hideGuide '
      'releaseIsolation=$releaseIsolation '
      'signal=${reportFailures ? 'home' : 'error'}$suffix',
    );
    String? firstFailure;
    void failed(String detail) {
      firstFailure ??= detail;
      if (reportFailures) {
        _report(LifecycleErrorKind.cleanupFailed, detail, inst);
      } else {
        Log.lifecycle.warning(detail);
      }
    }

    Future<void> showLauncher() async {
      try {
        await _compositor.showLauncher();
      } catch (e) {
        failed('could not return to launcher$suffix: $e');
      }
    }

    if (hideGuide) {
      try {
        await _guideWindow?.hide();
      } catch (e) {
        failed('could not hide Guide menu$suffix: $e');
      }
    }
    if (showLauncherFirst) await showLauncher();
    if (terminate) {
      if (resumeBeforeTerminate) {
        try {
          if (!_process.resume(inst.scope)) {
            Log.lifecycle.warning(
              'could not resume "${inst.id}" before terminate$suffix',
            );
          }
        } catch (e) {
          Log.lifecycle.warning(
            'could not resume "${inst.id}" before terminate$suffix: $e',
          );
        }
      }
      try {
        await _process.terminate(inst.scope, _closeTimeout());
      } catch (e) {
        failed('$terminateLabel: $e');
      }
    }
    if (clearRecord) {
      try {
        await _pausedStore.clear();
      } catch (e) {
        failed('could not clear paused session$suffix: $e');
      }
    }
    if (!showLauncherFirst) await showLauncher();
    if (releaseIsolation) {
      try {
        await _input.release();
      } catch (e) {
        _report(LifecycleErrorKind.inputStuck, '$suffix: $e');
      }
    }
    return firstFailure;
  }
}
