// The launch sequence: start the process, wait for its window, present it. It
// only reports what happened: the reservation, state transitions, reports,
// signals and teardown stay with [AppController].

import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_options.dart';
import 'package:switch_launcher/src/lifecycle/ports/compositor_port.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/lifecycle/window_tracker.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

sealed class LaunchOutcome {
  const LaunchOutcome();
}

/// The window is on screen. The caller still has to check the session: a close
/// may run before it reads this.
final class LaunchPresented extends LaunchOutcome {
  const LaunchPresented(this.inst);

  final AppInstance inst;
}

/// Given up before any process was followed.
final class LaunchCancelled extends LaunchOutcome {
  const LaunchCancelled();
}

/// No process to follow.
final class LaunchNotStarted extends LaunchOutcome {
  const LaunchNotStarted(this.kind, this.detail);

  final LifecycleErrorKind kind;
  final Object detail;
}

/// The followed process did not make it to the screen: the session must end.
final class LaunchStartFailed extends LaunchOutcome {
  const LaunchStartFailed(
    this.inst,
    this.kind,
    this.reason, {
    required this.presentationAttempted,
  });

  final AppInstance inst;
  final LifecycleErrorKind kind;
  final String reason;

  /// Whether the screen may have left the launcher, should the session be
  /// closed before this is handled.
  final bool presentationAttempted;
}

/// The session stopped starting (closed) while the sequence was waiting.
final class LaunchAbandoned extends LaunchOutcome {
  const LaunchAbandoned({required this.presentationAttempted});

  /// True when the launcher may have to be brought back. An unexpected error
  /// counts, whichever step threw it.
  final bool presentationAttempted;
}

class LaunchPipeline {
  const LaunchPipeline({
    required CompositorPort compositor,
    required ProcessPort process,
    required WindowTracker windows,
    required LifecycleOptions Function() options,
  }) : _compositor = compositor,
       _process = process,
       _windows = windows,
       _options = options;

  final CompositorPort _compositor;
  final ProcessPort _process;
  final WindowTracker _windows;

  /// Read late: a reload may change the timeouts during a launch.
  final LifecycleOptions Function() _options;

  /// [isCancelled] is polled by the process port until the process is followed.
  /// [onFollowed] runs synchronously as soon as it is, and must make
  /// [isStarting] true for that session.
  Future<LaunchOutcome> run(
    CatalogApplication entry, {
    required bool Function() isCancelled,
    required bool Function() isDisposed,
    required void Function(AppInstance inst) onFollowed,
    required bool Function(AppInstance inst) isStarting,
  }) async {
    final launching = Stopwatch()..start();
    Log.lifecycle.info(
      'launch "${entry.id}" (${entry.title}), profile=${entry.launchSpec.profile.name} '
      'fullscreen=${entry.launchSpec.fullscreen} steam=${entry.launchSpec.steamAppId}',
    );

    final AppInstance inst;
    try {
      inst = AppInstance(
        entry: entry,
        launch: await _process.launch(entry, isCancelled: isCancelled),
      );
    } on ProcessLaunchCancelledException {
      Log.lifecycle.info(
        'launch "${entry.id}" cancelled before the process was followed',
      );
      return const LaunchCancelled();
    } on ProcessLaunchException catch (e) {
      return LaunchNotStarted(_errorKind(e.reason), e);
    } catch (e, st) {
      Log.lifecycle.severe('launch "${entry.id}": spawn failed', e, st);
      return LaunchNotStarted(LifecycleErrorKind.launchFailed, e);
    }

    Log.lifecycle.info(
      'process followed: pid=${inst.pid} ${inst.scope} '
      '(${launching.elapsedMilliseconds} ms since launch)',
    );
    onFollowed(inst);

    try {
      final window = await _windows.waitFor(
        inst,
        timeout: inst.scope.isTree
            ? _options().steamWindowTimeout
            : _options().launchTimeout,
        isCancelled: () => isDisposed() || !isStarting(inst),
      );
      // A close may have run while the compositor was being polled.
      if (!isStarting(inst)) {
        return const LaunchAbandoned(presentationAttempted: false);
      }
      if (window == null) {
        Log.lifecycle.warning(
          'no window for pid=${inst.pid} ${inst.scope} after '
          '${launching.elapsedMilliseconds} ms (alive=${_process.isAlive(inst.scope)})',
        );
        return LaunchStartFailed(
          inst,
          LifecycleErrorKind.noWindow,
          'no window appeared within timeout',
          presentationAttempted: false,
        );
      }
      Log.lifecycle.info(
        'window found: id=${window.id} app_id=${window.appId} '
        'class=${window.windowClass} pid=${window.pid} '
        '(${launching.elapsedMilliseconds} ms since launch)',
      );

      inst.attachWindow(window);

      await _compositor.presentApplication(
        window.id,
        fullscreen: entry.launchSpec.fullscreen,
      );
      if (!isStarting(inst)) {
        return const LaunchAbandoned(presentationAttempted: true);
      }

      Log.lifecycle.info(
        'presented "${inst.id}" (${launching.elapsedMilliseconds} ms since launch)',
      );
      return LaunchPresented(inst);
    } catch (e, st) {
      Log.lifecycle.severe('launch "${entry.id}": setup failed', e, st);
      if (!isStarting(inst)) {
        return const LaunchAbandoned(presentationAttempted: true);
      }
      return LaunchStartFailed(
        inst,
        LifecycleErrorKind.launchFailed,
        'lifecycle setup failed: $e',
        presentationAttempted: true,
      );
    }
  }

  static LifecycleErrorKind _errorKind(
    ProcessLaunchFailure failure,
  ) => switch (failure) {
    ProcessLaunchFailure.steamElsewhere => LifecycleErrorKind.steamElsewhere,
    ProcessLaunchFailure.steamNotStarted => LifecycleErrorKind.steamNotStarted,
  };
}
