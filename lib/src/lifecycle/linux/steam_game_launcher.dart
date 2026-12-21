// Lancement d'un jeu Steam (§6.1).
//
// The Steam client starts a game through its `reaper`
// (`reaper SteamLaunch AppId=<id> -- …`), which neither calls setsid nor
// setpgid, so the game shares the client's process group. The launcher hands
// the `steam://` URL to the client, untracked, then follows the reaper's
// process tree: pausing or closing the game never touches Steam itself.

import 'dart:io';

import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/linux/proc_fs.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Starts a program that the launcher does not follow (the Steam client).
typedef DetachedStarter =
    Future<void> Function(
      String executable,
      List<String> arguments,
      String? cwd,
    );

class SteamGameLauncher {
  const SteamGameLauncher({
    required ProcFs proc,
    required DetachedStarter startDetached,
    required bool Function(ProcessScope scope) isAlive,
    required String? display,
    this.startTimeout = const Duration(minutes: 3),
    this.pollInterval = const Duration(milliseconds: 250),
  }) : _proc = proc,
       _startDetached = startDetached,
       _isAlive = isAlive,
       _display = display;

  /// English, translated by the UI (`AppStrings`).
  static const elsewhereMessage =
      'Steam is open on the desktop: close it to launch this game.';
  static const failedMessage = 'Steam did not start the game.';

  final ProcFs _proc;
  final DetachedStarter _startDetached;
  final bool Function(ProcessScope scope) _isAlive;

  /// `$DISPLAY` of the launcher.
  final String? _display;

  /// How long the Steam client may take (update, login, cloud sync) before
  /// the game's reaper appears.
  final Duration startTimeout;
  final Duration pollInterval;

  Future<ProcessLaunch> launch(
    ApplicationLaunchSpec spec,
    int appId, {
    bool Function()? isCancelled,
  }) async {
    Log.process.info(
      'steam game $appId: handing ${spec.executable} to the client '
      '(DISPLAY=${_display ?? '-'}, timeout ${startTimeout.inSeconds} s)',
    );
    // A client on another display (KDE's, in Desktop mode) would receive the
    // URL and open the game where the launcher's compositor cannot see it.
    if (_clientDisplays().any((other) => other != _display)) {
      Log.process.warning(
        'steam game $appId: client runs on another DISPLAY, refusing',
      );
      throw const ProcessLaunchException(elsewhereMessage);
    }
    try {
      await _startDetached(spec.executable, spec.arguments, spec.cwd);
    } on ProcessException catch (e) {
      Log.process.severe('steam game $appId: cannot start the client', e);
      throw const ProcessLaunchException(failedMessage);
    }
    final root = await _awaitReaper(appId, isCancelled);
    final scope = ProcessScope.tree(root);
    return ProcessLaunch(
      process: _PolledProcess(root, () => _isAlive(scope), pollInterval),
      scope: scope,
      startTimeTicks: _proc.stat(root)?.startTime,
    );
  }

  Future<int> _awaitReaper(int appId, bool Function()? isCancelled) async {
    final waiting = Stopwatch()..start();
    while (true) {
      if (isCancelled?.call() ?? false) {
        Log.process.info(
          'steam game $appId: wait cancelled after ${waiting.elapsedMilliseconds} ms',
        );
        throw const ProcessLaunchCancelledException();
      }
      final root = _reaperOf(appId);
      if (root != null) {
        Log.process.info(
          'steam game $appId: reaper pid=$root found after '
          '${waiting.elapsedMilliseconds} ms, following its tree',
        );
        return root;
      }
      if (waiting.elapsed >= startTimeout) {
        Log.process.severe(
          'steam game $appId: no reaper after ${startTimeout.inSeconds} s',
        );
        throw const ProcessLaunchException(failedMessage);
      }
      await Future<void>.delayed(pollInterval);
    }
  }

  /// `DISPLAY` of each running Steam client (`…/Steam/…/steam`).
  Iterable<String?> _clientDisplays() sync* {
    for (final pid in _proc.pids()) {
      final executable = _proc.argv(pid).firstOrNull ?? '';
      if (!executable.contains('/Steam/') ||
          executable.split('/').last != 'steam') {
        continue;
      }
      final display = _proc.environmentVariable(pid, 'DISPLAY');
      if (display.readable) yield display.value;
    }
  }

  /// The oldest reaper running [appId], or null.
  int? _reaperOf(int appId) {
    int? found;
    for (final pid in _proc.pids()) {
      final argv = _proc.argv(pid);
      if (argv.isEmpty || argv.first.split('/').last != 'reaper') continue;
      if (!argv.contains('SteamLaunch') || !argv.contains('AppId=$appId')) {
        continue;
      }
      if (found == null || pid < found) found = pid;
    }
    return found;
  }
}

/// Exit of a process the launcher did not spawn: polled, since only its
/// parent can wait for it.
class _PolledProcess implements ProcessHandle {
  _PolledProcess(this.pid, this._isAlive, this._interval);

  @override
  final int pid;
  final bool Function() _isAlive;
  final Duration _interval;

  @override
  late final Future<int> exitCode = _wait();

  Future<int> _wait() async {
    while (_isAlive()) {
      await Future<void>.delayed(_interval);
    }
    return 0;
  }
}
