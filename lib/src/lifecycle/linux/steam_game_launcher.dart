// Lancement d'un jeu Steam (§6.1).
//
// The Steam client starts a game through its `reaper`
// (`reaper SteamLaunch AppId=<id> -- …`), which neither calls setsid nor
// setpgid, so the game shares the client's process group. The launcher hands
// the `steam://` URL to the client, untracked, then follows the reaper's
// process tree: pausing or closing the game never touches Steam itself.
//
// Once a game ends, a client that the launcher started may be asked to quit
// (`close_steam_after_game`); one that was already running never is.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/linux/proc_fs.dart';
import 'package:switch_launcher/src/lifecycle/linux/steam_launch_options.dart';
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
  SteamGameLauncher({
    required ProcFs proc,
    required DetachedStarter startDetached,
    required Future<void> Function(ProcessScope scope) exited,
    required String? display,
    this.startTimeout = const Duration(minutes: 3),
    this.pollInterval = const Duration(milliseconds: 250),
    bool Function() closeAfterGame = _keepOpen,
    Timer Function(Duration, void Function()) createTimer = Timer.new,
    this.shutdownDelay = const Duration(seconds: 5),
    this.shutdownTimeout = const Duration(seconds: 30),
    SteamLaunchOptions? options,
  }) : _proc = proc,
       _startDetached = startDetached,
       _exited = exited,
       _display = display,
       _closeAfterGame = closeAfterGame,
       _createTimer = createTimer,
       _options = options;

  static bool _keepOpen() => false;

  final ProcFs _proc;
  final DetachedStarter _startDetached;
  final Future<void> Function(ProcessScope scope) _exited;

  /// Null: the launch options of the games are left alone.
  final SteamLaunchOptions? _options;

  /// `$DISPLAY` of the launcher.
  final String? _display;

  /// How long the Steam client may take (update, login, cloud sync) before
  /// the game's reaper appears.
  final Duration startTimeout;
  final Duration pollInterval;

  /// The setting, read when a game ends.
  final bool Function() _closeAfterGame;
  final Timer Function(Duration, void Function()) _createTimer;

  /// Grace before the client is asked to quit: another game chosen right
  /// away keeps it.
  final Duration shutdownDelay;

  /// How long our command may take to run once the game's reaper is there.
  static const optionsTimeout = Duration(seconds: 2);

  /// How long a launch waits for a client that is quitting.
  final Duration shutdownTimeout;

  /// The running client was started by this launcher.
  bool _ownsClient = false;

  /// Its processes (pid → start time), to tell it from a newer client.
  Map<int, int?> _client = const {};

  /// Steam launches under way and games still running.
  int _busy = 0;
  bool _shutdownWanted = false;
  bool _shuttingDown = false;
  bool _disposed = false;
  Timer? _shutdownTimer;

  /// Forgets a pending shutdown: the client outlives the launcher.
  void dispose() {
    _disposed = true;
    _shutdownTimer?.cancel();
  }

  Future<ProcessLaunch> launch(
    ApplicationLaunchSpec spec,
    int appId, {
    bool Function()? isCancelled,
  }) async {
    _busy++;
    _shutdownTimer?.cancel();
    try {
      return await _launch(spec, appId, isCancelled);
    } catch (_) {
      await _options?.release(appId);
      _rememberClient();
      _busy--;
      _scheduleShutdown(spec);
      rethrow;
    }
  }

  Future<ProcessLaunch> _launch(
    ApplicationLaunchSpec spec,
    int appId,
    bool Function()? isCancelled,
  ) async {
    Log.process.info(
      'steam game $appId: handing ${spec.executable} to the client '
      '(DISPLAY=${_display ?? '-'}, timeout ${startTimeout.inSeconds} s)',
    );
    if (_shuttingDown) await _awaitClientGone(appId, isCancelled);
    // A client on another display (KDE's, in Desktop mode) would receive the
    // URL and open the game where the launcher's compositor cannot see it.
    if (_clientElsewhere()) {
      Log.process.warning(
        'steam game $appId: client runs on another DISPLAY, refusing',
      );
      throw const ProcessLaunchException(ProcessLaunchFailure.steamElsewhere);
    }
    if (!_clientRunning()) {
      _ownsClient = true;
      _client = const {};
    } else if (_ownsClient && !_isRememberedClient()) {
      _ownsClient = false;
    }
    final asked = spec.wrapper.isNotEmpty || spec.environment.isNotEmpty;
    var issue = await _options?.arrange(
      appId,
      wrapper: spec.wrapper,
      environment: spec.environment,
      clientRunning: _clientRunning,
    );
    try {
      await _startDetached(spec.executable, spec.arguments, spec.cwd);
    } on ProcessException catch (e) {
      Log.process.severe('steam game $appId: cannot start the client', e);
      throw const ProcessLaunchException(ProcessLaunchFailure.steamNotStarted);
    }
    final root = await _awaitReaper(appId, isCancelled);
    _rememberClient();
    _shutdownWanted = false;
    if (asked && issue == null && !await _optionsRead(appId)) {
      issue = StoreOptionsIssue.ignored;
    }
    if (issue != null) {
      Log.process.warning('steam game $appId: launch options ${issue.name}');
    }
    final scope = ProcessScope.tree(root);
    // Followed from now on, whoever listens to the exit code.
    final gone = _exited(scope).then((_) {
      _busy--;
      _shutdownWanted = _closeAfterGame();
      _scheduleShutdown(spec);
      return 0;
    });
    return ProcessLaunch(
      process: _FollowedProcess(root, gone),
      scope: scope,
      startTimeTicks: _proc.stat(root)?.startTime,
      storeIssue: issue,
    );
  }

  /// Steam may have dropped our command (its cloud, another edit): the plan is
  /// then still there once the game runs.
  Future<bool> _optionsRead(int appId) async {
    final options = _options;
    if (options == null) return false;
    final waiting = Stopwatch()..start();
    while (!await options.wasRead(appId)) {
      if (waiting.elapsed >= optionsTimeout) {
        await options.release(appId);
        return false;
      }
      await Future<void>.delayed(pollInterval);
    }
    return true;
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
      final root = await _findReaper(_proc, appId);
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
        throw const ProcessLaunchException(
          ProcessLaunchFailure.steamNotStarted,
        );
      }
      await Future<void>.delayed(pollInterval);
    }
  }

  void _scheduleShutdown(ApplicationLaunchSpec spec) {
    if (_disposed || _busy > 0 || !_shutdownWanted || !_ownsClient) return;
    _shutdownTimer?.cancel();
    _shutdownTimer = _createTimer(shutdownDelay, () => _shutdown(spec));
  }

  Future<void> _shutdown(ApplicationLaunchSpec spec) async {
    if (_disposed || _busy > 0) return;
    _shutdownWanted = false;
    if (!_clientRunning() || !_isRememberedClient() || _clientElsewhere()) {
      _ownsClient = false;
      return;
    }
    Log.process.info('asking the Steam client to quit');
    _shuttingDown = true;
    try {
      await _startDetached(spec.executable, const ['-shutdown'], spec.cwd);
    } catch (e) {
      _shuttingDown = false;
      Log.process.warning('cannot shut the Steam client down', e);
    }
  }

  /// A client that is quitting would swallow the next game's URL.
  Future<void> _awaitClientGone(int appId, bool Function()? isCancelled) async {
    final waiting = Stopwatch()..start();
    while (_shuttingDown && _clientRunning()) {
      if (isCancelled?.call() ?? false) {
        throw const ProcessLaunchCancelledException();
      }
      if (waiting.elapsed >= shutdownTimeout) {
        Log.process.warning(
          'steam game $appId: client still there after '
          '${shutdownTimeout.inSeconds} s, launching anyway',
        );
        break;
      }
      await Future<void>.delayed(pollInterval);
    }
    _shuttingDown = false;
  }

  /// The client binary (`…/Steam/…/steam`).
  static bool _isClient(String executable) =>
      executable.contains('/Steam/') && executable.split('/').last == 'steam';

  /// True as soon as a client runs or boots (`steam.sh`, its web helper).
  bool _clientRunning() => _proc.pids().any((pid) {
    final argv = _proc.argv(pid);
    if (argv.isEmpty) return false;
    return _isClient(argv.first) ||
        argv.first.split('/').last == 'steamwebhelper' ||
        argv.take(2).any((a) => a.split('/').last == 'steam.sh');
  });

  Map<int, int?> _clientProcesses() => {
    for (final pid in _proc.pids())
      if (_isClient(_proc.argv(pid).firstOrNull ?? ''))
        pid: _proc.stat(pid)?.startTime,
  };

  void _rememberClient() {
    if (!_ownsClient || _shuttingDown) return;
    final found = _clientProcesses();
    if (_client.isEmpty) _client = found;
  }

  /// True while no identity was seen yet.
  bool _isRememberedClient() =>
      _client.isEmpty ||
      _clientProcesses().entries.any(
        (e) => _client.containsKey(e.key) && _client[e.key] == e.value,
      );

  bool _clientElsewhere() => _clientProcesses().keys.any((pid) {
    final display = _proc.environmentVariable(pid, 'DISPLAY');
    return display.readable && display.value != _display;
  });
}

/// The oldest reaper running [appId], or null. Off the calling thread: the
/// wait repeats while the launch screen is animated.
Future<int?> _findReaper(ProcFs proc, int appId) => Isolate.run(() {
  int? found;
  for (final pid in proc.pids()) {
    final argv = proc.argv(pid);
    if (argv.isEmpty || argv.first.split('/').last != 'reaper') continue;
    if (!argv.contains('SteamLaunch') || !argv.contains('AppId=$appId')) {
      continue;
    }
    if (found == null || pid < found) found = pid;
  }
  return found;
});

/// A process the launcher did not spawn: its exit code is unknown, only its
/// parent can read it.
class _FollowedProcess implements ProcessHandle {
  _FollowedProcess(this.pid, this.exitCode);

  @override
  final int pid;

  @override
  final Future<int> exitCode;
}
