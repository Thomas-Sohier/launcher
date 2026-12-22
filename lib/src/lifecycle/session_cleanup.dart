// Étapes de nettoyage d'une fin de session. Chacune est gardée : un échec ne
// saute jamais la suivante. Les transitions d'état restent à [AppController].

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

  /// Le launcher reprend toujours l'écran ; les autres étapes sont au choix.
  /// Avec [alreadyReported], un échec n'est que journalisé.
  Future<void> run(
    AppInstance inst, {
    required bool terminate,
    required bool clearPersisted,
    required bool hideGuide,
    required bool releaseIsolation,
    required bool alreadyReported,
    String suffix = '',
    String terminateLabel = 'Could not terminate application',
  }) async {
    // A failed session already has its message: a cleanup step must not
    // replace it, except a controller left grabbed.
    void failed(String detail) {
      if (alreadyReported) {
        Log.lifecycle.warning(detail);
      } else {
        _report(LifecycleErrorKind.cleanupFailed, detail, inst);
      }
    }

    if (hideGuide) {
      try {
        await _guideWindow?.hide();
      } catch (e) {
        failed('could not hide Guide menu$suffix: $e');
      }
    }
    if (terminate) {
      try {
        await _process.terminate(inst.scope, _closeTimeout());
      } catch (e) {
        failed('$terminateLabel: $e');
      }
    }
    if (clearPersisted) {
      try {
        await _pausedStore.clear();
      } catch (e) {
        failed('could not clear paused session$suffix: $e');
      }
    }
    try {
      await _compositor.showLauncher();
    } catch (e) {
      failed('could not return to launcher$suffix: $e');
    }
    if (releaseIsolation) {
      try {
        await _input.release();
      } catch (e) {
        _report(LifecycleErrorKind.inputStuck, '$suffix: $e');
      }
    }
  }
}
