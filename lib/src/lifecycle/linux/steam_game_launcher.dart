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
//
// Big Picture is the client itself: [SteamGameLauncher.openClient] follows it
// until it quits, and closing it asks it to quit, whoever started it.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:switch_launcher/src/domain/launch_spec.dart';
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

/// What the launcher holds over the Steam client.
sealed class _Client {
  const _Client();
}

/// None, or one the launcher did not start: it is never asked to quit.
final class _NotOurs extends _Client {
  const _NotOurs();
}

/// Started by this launcher.
final class _Ours extends _Client {
  const _Ours(this.processes, {this.close});

  /// pid → start time, to tell it from a newer client. Empty while not seen
  /// yet.
  final Map<int, int?> processes;

  /// Set once a game of this client ends asking for it to quit, until the next
  /// game starts.
  final _Close? close;
}

/// The request to quit a client.
final class _Close {
  const _Close([this.timer]);

  /// Armed once no launch or game is left.
  final Timer? timer;
}

/// Ours, asked to quit and maybe still there.
final class _Quitting extends _Client {
  const _Quitting(this.processes);

  final Map<int, int?> processes;
}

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
    this.clientQuitTimeout = const Duration(seconds: 10),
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

  /// How long closing Big Picture lets the client quit by itself.
  final Duration clientQuitTimeout;

  _Client _client = const _NotOurs();

  /// Steam launches under way and games still running.
  int _busy = 0;

  /// The client followed as an application (Big Picture), and how to ask it to
  /// quit.
  ({ProcessScope scope, ApplicationLaunchSpec spec})? _opened;

  bool _disposed = false;

  /// Forgets a pending shutdown: the client outlives the launcher.
  void dispose() {
    _disposed = true;
    _cancelShutdown();
  }

  Future<ProcessLaunch> launch(
    ApplicationLaunchSpec spec,
    int appId, {
    bool Function()? isCancelled,
  }) async {
    _busy++;
    _cancelShutdown();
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

  /// Opens the client's own interface and follows the client until it quits.
  Future<ProcessLaunch> openClient(
    ApplicationLaunchSpec spec, {
    bool Function()? isCancelled,
  }) async {
    _busy++;
    _cancelShutdown();
    try {
      if (_client is _Quitting) await _awaitClientGone('client', isCancelled);
      if (_clientElsewhere()) {
        Log.process.warning('steam client runs on another DISPLAY, refusing');
        throw const ProcessLaunchException(ProcessLaunchFailure.steamElsewhere);
      }
      try {
        await _startDetached(spec.executable, spec.arguments, spec.cwd);
      } on ProcessException catch (e) {
        Log.process.severe('cannot start the Steam client', e);
        throw const ProcessLaunchException(
          ProcessLaunchFailure.steamNotStarted,
        );
      }
      final root = await _awaitClient(isCancelled);
      final scope = ProcessScope.tree(root);
      _opened = (scope: scope, spec: spec);
      // Followed as an application: no longer one to quit behind a game.
      _client = const _NotOurs();
      final gone = _exited(scope).then((_) {
        _busy--;
        if (_opened?.scope == scope) _opened = null;
        return 0;
      });
      return ProcessLaunch(
        process: _FollowedProcess(root, gone),
        scope: scope,
        startTimeTicks: _proc.stat(root)?.startTime,
      );
    } catch (_) {
      _busy--;
      _scheduleShutdown(spec);
      rethrow;
    }
  }

  /// Asks the client followed as [scope] to quit, which saves its state, and
  /// waits up to [clientQuitTimeout]. Nothing for any other application.
  Future<void> quitClient(ProcessScope scope) async {
    final opened = _opened;
    if (opened == null || opened.scope != scope) return;
    Log.process.info('asking the Steam client to quit');
    try {
      await _startDetached(opened.spec.executable, const [
        '-shutdown',
      ], opened.spec.cwd);
    } on ProcessException catch (e) {
      Log.process.warning('cannot ask the Steam client to quit', e);
      return;
    }
    await _exited(scope).timeout(clientQuitTimeout, onTimeout: () {});
  }

  /// The process the whole client hangs from: `steam.sh`, which restarts the
  /// client after an update, else the client itself.
  Future<int> _awaitClient(bool Function()? isCancelled) async {
    final waiting = Stopwatch()..start();
    while (true) {
      if (isCancelled?.call() ?? false) {
        throw const ProcessLaunchCancelledException();
      }
      final clients = _clientProcesses().keys.toList()..sort();
      if (clients.firstOrNull case final client?) {
        var root = client;
        for (
          var parent = _proc.stat(root)?.parent;
          parent != null && _isClientScript(_proc.argv(parent));
          parent = _proc.stat(root)?.parent
        ) {
          root = parent;
        }
        Log.process.info('steam client: pid=$client, following $root');
        return root;
      }
      if (waiting.elapsed >= startTimeout) {
        Log.process.severe('no Steam client after ${startTimeout.inSeconds} s');
        throw const ProcessLaunchException(
          ProcessLaunchFailure.steamNotStarted,
        );
      }
      await Future<void>.delayed(pollInterval);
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
    if (_client is _Quitting) {
      await _awaitClientGone('game $appId', isCancelled);
    }
    // A client on another display (KDE's, in Desktop mode) would receive the
    // URL and open the game where the launcher's compositor cannot see it.
    if (_clientElsewhere()) {
      Log.process.warning(
        'steam game $appId: client runs on another DISPLAY, refusing',
      );
      throw const ProcessLaunchException(ProcessLaunchFailure.steamElsewhere);
    }
    if (!_clientRunning()) {
      // The URL below starts it.
      _client = const _Ours({});
    } else if (_client case _Ours(
      :final processes,
    ) when !_isSameClient(processes)) {
      _client = const _NotOurs();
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
    _dropCloseRequest();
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
      if (_client case _Ours(:final processes)) {
        _client = _Ours(
          processes,
          close: _closeAfterGame() ? const _Close() : null,
        );
      }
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
    if (_disposed || _busy > 0) return;
    if (_client case _Ours(:final processes, close: _?)) {
      _cancelShutdown();
      _client = _Ours(
        processes,
        close: _Close(_createTimer(shutdownDelay, () => _shutdown(spec))),
      );
    }
  }

  /// Disarms the timer: the request stands.
  void _cancelShutdown() {
    if (_client case _Ours(:final processes, close: _Close(:final timer?))) {
      timer.cancel();
      _client = _Ours(processes, close: const _Close());
    }
  }

  void _dropCloseRequest() {
    if (_client case _Ours(:final processes)) _client = _Ours(processes);
  }

  Future<void> _shutdown(ApplicationLaunchSpec spec) async {
    if (_disposed || _busy > 0) return;
    final client = _client;
    if (client is! _Ours || client.close == null) return;
    if (!_clientRunning() ||
        !_isSameClient(client.processes) ||
        _clientElsewhere()) {
      _client = const _NotOurs();
      return;
    }
    Log.process.info('asking the Steam client to quit');
    _client = _Quitting(client.processes);
    try {
      await _startDetached(spec.executable, const ['-shutdown'], spec.cwd);
    } catch (e) {
      _stopWaitingForExit();
      Log.process.warning('cannot shut the Steam client down', e);
    }
  }

  /// The client is no longer expected to leave: it stays ours.
  void _stopWaitingForExit() {
    if (_client case _Quitting(:final processes)) _client = _Ours(processes);
  }

  /// A client that is quitting would swallow the next game's URL.
  Future<void> _awaitClientGone(
    String what,
    bool Function()? isCancelled,
  ) async {
    final waiting = Stopwatch()..start();
    while (_client is _Quitting && _clientRunning()) {
      if (isCancelled?.call() ?? false) {
        throw const ProcessLaunchCancelledException();
      }
      if (waiting.elapsed >= shutdownTimeout) {
        Log.process.warning(
          'steam $what: client still there after '
          '${shutdownTimeout.inSeconds} s, launching anyway',
        );
        break;
      }
      await Future<void>.delayed(pollInterval);
    }
    _stopWaitingForExit();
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
        _isClientScript(argv);
  });

  static bool _isClientScript(List<String> argv) =>
      argv.take(2).any((a) => a.split('/').last == 'steam.sh');

  Map<int, int?> _clientProcesses() => {
    for (final pid in _proc.pids())
      if (_isClient(_proc.argv(pid).firstOrNull ?? ''))
        pid: _proc.stat(pid)?.startTime,
  };

  /// Records which processes our client is, the first time they are seen.
  void _rememberClient() {
    if (_client case _Ours(
      :final processes,
      :final close,
    ) when processes.isEmpty) {
      _client = _Ours(_clientProcesses(), close: close);
    }
  }

  /// True while no identity was seen yet.
  bool _isSameClient(Map<int, int?> known) =>
      known.isEmpty ||
      _clientProcesses().entries.any(
        (e) => known.containsKey(e.key) && known[e.key] == e.value,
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
