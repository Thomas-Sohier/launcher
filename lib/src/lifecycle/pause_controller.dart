// The pause and resume sequences. They only report what happened: telling the
// player, ending the session and handling the Guide window and the input stay
// with [AppController].

import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/lifecycle/ports/compositor_port.dart';
import 'package:switch_launcher/src/lifecycle/ports/paused_session_store.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

sealed class PauseResult {
  const PauseResult();
}

final class PauseSucceeded extends PauseResult {
  const PauseSucceeded();
}

/// The session cannot be kept.
final class PauseFailed extends PauseResult {
  const PauseFailed(this.kind, this.reason);

  final LifecycleErrorKind kind;
  final String reason;
}

sealed class ResumeResult {
  const ResumeResult();
}

final class ResumeSucceeded extends ResumeResult {
  const ResumeSucceeded();
}

/// The session ended during the sequence: there is nothing left to restore.
final class ResumeSessionGone extends ResumeResult {
  const ResumeSessionGone();
}

/// The process is dead, or the state is stuck in `resuming`, from which the
/// state machine only allows `running` or `failed`.
final class ResumeSessionLost extends ResumeResult {
  const ResumeSessionLost(this.error);

  final Object error;
}

/// An application that was never paused could not be shown; it still runs.
final class ResumePresentationFailed extends ResumeResult {
  const ResumePresentationFailed(this.error);

  final Object error;
}

class PauseController {
  const PauseController({
    required CompositorPort compositor,
    required ProcessPort process,
    required PausedSessionStore pausedStore,
    required void Function(AppInstance inst, LifecycleState to) emit,
    required bool Function(AppInstance inst) isActive,
  }) : _compositor = compositor,
       _process = process,
       _pausedStore = pausedStore,
       _emit = emit,
       _isActive = isActive;

  final CompositorPort _compositor;
  final ProcessPort _process;
  final PausedSessionStore _pausedStore;
  final void Function(AppInstance inst, LifecycleState to) _emit;
  final bool Function(AppInstance inst) _isActive;

  /// The record is written before SIGSTOP, so that a crash in between never
  /// leaves a frozen application nobody knows about.
  ///
  /// With [keepOnScreen] the frozen application stays in front.
  Future<PauseResult> pause(
    AppInstance inst, {
    required String context,
    bool keepOnScreen = false,
  }) async {
    Log.lifecycle.info('pausing "${inst.id}" for $context (SIGSTOP)');
    _emit(inst, LifecycleState.pausing);
    try {
      await _pausedStore.write(inst.identity);
    } catch (e) {
      return PauseFailed(
        LifecycleErrorKind.pauseFailed,
        'paused session could not be persisted: $e',
      );
    }
    String? failure;
    var kind = LifecycleErrorKind.pauseFailed;
    var stopped = false;
    try {
      if (!_process.pause(inst.scope)) {
        failure = 'could not stop process group';
      } else if (!_process.isAlive(inst.scope)) {
        failure = 'application exited while pausing';
        kind = LifecycleErrorKind.appStopped;
      } else {
        stopped = true;
      }
    } catch (error) {
      failure = 'could not pause application for $context: $error';
    }
    if (failure == null) {
      try {
        if (!keepOnScreen) {
          await _compositor.showLauncher();
          inst.inFront = false;
        }
        _emit(inst, LifecycleState.paused);
        return const PauseSucceeded();
      } catch (error) {
        failure = 'could not return to launcher after pause: $error';
      }
    }
    // Wake the process before clearing the record or returning so a subsequent
    // SIGTERM in teardown is delivered instead of sitting behind SIGSTOP.
    if (stopped) {
      try {
        if (!_process.resume(inst.scope)) {
          Log.lifecycle.warning(
            'could not resume "${inst.id}" after failed pause',
          );
        }
      } catch (error) {
        Log.lifecycle.warning(
          'could not resume "${inst.id}" after failed pause: $error',
        );
      }
    }
    try {
      await _pausedStore.clear();
    } catch (error) {
      Log.lifecycle.warning('could not clear paused session: $error');
    }
    return PauseFailed(kind, failure);
  }

  /// Puts the application back on screen, waking it first when it is paused.
  /// An application still running only gets presented: no signal, no record.
  Future<ResumeResult> resume(AppInstance inst) async {
    try {
      if (inst.state == LifecycleState.paused) {
        _emit(inst, LifecycleState.resuming);
        if (!_process.resume(inst.scope)) {
          throw StateError('could not resume process group');
        }
        if (!_process.isAlive(inst.scope)) {
          throw StateError('application exited while resuming');
        }
      }
      await _compositor.showApplication(inst.windowId);
      inst.inFront = true;
      if (!_isActive(inst)) return const ResumeSessionGone();
      if (!_process.isAlive(inst.scope)) {
        throw StateError('application exited while returning to session');
      }
      if (inst.state == LifecycleState.resuming) {
        await _pausedStore.clear();
        if (!_isActive(inst)) return const ResumeSessionGone();
        _emit(inst, LifecycleState.running);
      }
      return const ResumeSucceeded();
    } catch (error) {
      if (!_isActive(inst)) return const ResumeSessionGone();
      return inst.state == LifecycleState.resuming || !_isAlive(inst)
          ? ResumeSessionLost(error)
          : ResumePresentationFailed(error);
    }
  }

  /// A process that cannot be inspected is not one to keep.
  bool _isAlive(AppInstance inst) {
    try {
      return _process.isAlive(inst.scope);
    } catch (_) {
      return false;
    }
  }
}
