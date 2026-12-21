// Layer 4 — process spawning & group control (§6.1, §11).
//
// Each app is launched in its *own process group* so lifecycle signals reach
// the whole tree (§6.1). We achieve this with `setsid`, which puts the program
// in a new session (and thus a new process group whose leader is the program
// itself). Because Dart's child is not a process-group leader, `setsid` execs
// in place rather than forking, so the returned PID *is* the program's PID.
// To be robust regardless, we read the real PGID back from /proc/<pid>/stat.
//
// A Steam game is different: the Steam client starts it through its `reaper`
// (`reaper SteamLaunch AppId=<id> -- …`), which neither calls setsid nor
// setpgid, so the game shares the client's process group. The launcher hands
// the `steam://` URL to the client, untracked, then follows the reaper's
// process tree: pausing or closing the game never touches Steam itself.

import 'dart:io';

import 'package:launcher_linux_ffi/posix_signals.dart';

import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class _DartProcessHandle implements ProcessHandle {
  const _DartProcessHandle(this._process);

  final Process _process;

  @override
  int get pid => _process.pid;

  @override
  Future<int> get exitCode => _process.exitCode;
}

/// Compatibilité de nom pour les consommateurs internes existants.
typedef LaunchResult = ProcessLaunch;

/// Starts a program that the launcher does not follow (the Steam client).
typedef DetachedStarter =
    Future<void> Function(
      String executable,
      List<String> arguments,
      String? cwd,
    );

Future<void> _startDetached(
  String executable,
  List<String> arguments,
  String? cwd,
) async {
  Log.process.info(
    'start detached: ${_argv(executable, arguments)} (cwd ${cwd ?? '-'})',
  );
  await Process.start(
    'setsid',
    ['--', executable, ...arguments],
    workingDirectory: cwd,
    mode: ProcessStartMode.detached,
  );
}

/// argv lisible et borné pour le journal (jamais l'environnement).
String _argv(String executable, List<String> arguments) {
  final line = [executable, ...arguments].join(' ');
  return line.length > 300 ? '${line.substring(0, 300)}…' : line;
}

class ProcessLauncher implements ProcessPort, ProcessIdentityPort {
  ProcessLauncher({
    PosixSignals? signals,
    String procRoot = '/proc',
    DetachedStarter startDetached = _startDetached,
    Map<String, String>? environment,
    this.steamStartTimeout = const Duration(minutes: 3),
    this.pollInterval = const Duration(milliseconds: 250),
  }) : _injectedSignals = signals,
       _procRoot = procRoot,
       _detached = startDetached,
       _environment = environment ?? Platform.environment;

  final PosixSignals? _injectedSignals;
  final String _procRoot;
  final DetachedStarter _detached;
  final Map<String, String> _environment;

  /// How long the Steam client may take (update, login, cloud sync) before
  /// the game's reaper appears.
  final Duration steamStartTimeout;
  final Duration pollInterval;

  /// Résolu à l'usage : construire un lanceur ne touche pas à la FFI POSIX,
  /// donc reste possible hors Linux (tests, repli).
  PosixSignals get _signals => _injectedSignals ?? PosixSignals.instance;

  /// Lance [entry] dans sa propre session et son propre groupe de processus via `setsid`.
  @override
  Future<LaunchResult> launch(
    CatalogApplication application, {
    bool Function()? isCancelled,
  }) async {
    final spec = application.launchSpec;
    final steamAppId = spec.steamAppId;
    if (steamAppId != null) {
      return _launchSteamGame(spec, steamAppId, isCancelled);
    }
    final args = <String>['--', spec.executable, ...spec.arguments];
    Log.process.info(
      'launch "${application.id}": setsid ${_argv(spec.executable, spec.arguments)} '
      '(cwd ${spec.cwd ?? '-'}, env overrides: '
      '${spec.environment.keys.isEmpty ? 'none' : spec.environment.keys.join(',')}, tree=${spec.processTree})',
    );

    final process = await Process.start(
      'setsid',
      args,
      workingDirectory: spec.cwd,
      environment: spec.environment,
      mode: ProcessStartMode.inheritStdio,
    );

    final pid = process.pid;
    // Right after the fork the child may not have called setsid() yet: its
    // stat still shows the launcher's group. Wait until it leads its own
    // group, or the launcher would follow (and later signal) itself.
    var stat = _stat(pid);
    final deadline = DateTime.now().add(const Duration(seconds: 1));
    while (stat != null &&
        stat.pgid != pid &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      stat = _stat(pid);
    }
    if (stat == null) {
      Log.process.warning(
        'pid $pid vanished right after spawn (no /proc stat)',
      );
    } else if (stat.pgid != pid) {
      Log.process.warning(
        'pid $pid still in group ${stat.pgid} after 1 s: setsid not done, '
        'signals may hit the wrong group',
      );
    }
    // setsid makes the child its own group leader: pgid == pid.
    final pgid = pid;
    final startTimeTicks = stat?.startTime;
    Log.process.info(
      'spawned "${application.id}": pid=$pid pgid=$pgid '
      'startTime=$startTimeTicks',
    );

    return ProcessLaunch(
      process: _DartProcessHandle(process),
      pid: pid,
      pgid: pgid,
      startTimeTicks: startTimeTicks,
      tree: spec.processTree,
    );
  }

  // --- Primitives de signaux déléguées à PosixSignals ---

  @override
  bool stopGroup(int pgid, {bool tree = false}) => _logged(
    'SIGSTOP',
    pgid,
    tree,
    tree ? _signalTree(pgid, Signals.sigstop) : _signals.stopGroup(pgid),
  );

  @override
  bool continueGroup(int pgid, {bool tree = false}) => _logged(
    'SIGCONT',
    pgid,
    tree,
    tree ? _signalTree(pgid, Signals.sigcont) : _signals.contGroup(pgid),
  );

  bool term(int pgid, {bool tree = false}) => _logged(
    'SIGTERM',
    pgid,
    tree,
    tree ? _signalTree(pgid, Signals.sigterm) : _signals.termGroup(pgid),
  );
  bool kill(int pgid, {bool tree = false}) => _logged(
    'SIGKILL',
    pgid,
    tree,
    tree ? _signalTree(pgid, Signals.sigkill) : _signals.killGroup(pgid),
  );

  bool _logged(String signal, int pgid, bool tree, bool sent) {
    final target = tree ? 'tree of $pgid' : 'group $pgid';
    if (sent) {
      Log.process.info('$signal sent to $target');
    } else {
      Log.process.warning('$signal NOT delivered to $target');
    }
    return sent;
  }

  /// The reaper outlives every process of its game (it is their
  /// subreaper), so the tree is alive exactly as long as its root.
  @override
  bool groupAlive(int pgid, {bool tree = false}) =>
      tree ? _signals.pidAlive(pgid) : _signals.groupAlive(pgid);

  @override
  bool identityMatches(PausedSessionRecord record) {
    if (!pidInGroup(record.pid, record.pgid, tree: record.tree)) return false;
    final expected = record.startTimeTicks;
    if (expected == null) return true;
    return _stat(record.pid)?.startTime == expected;
  }

  @override
  bool pidInGroup(int pid, int pgid, {bool tree = false}) {
    if (tree) return _treePids(pgid).contains(pid);
    return _stat(pid)?.pgid == pgid;
  }

  @override
  Set<int> groupPids(int pgid, {bool tree = false}) {
    if (tree) return _treePids(pgid);
    final pids = <int>{};
    for (final pid in _pids()) {
      if (pidInGroup(pid, pgid)) pids.add(pid);
    }
    return pids;
  }

  /// Arrêt gracieux avec secours forcé (§6.9) :
  /// 1. SIGTERM + SIGCONT (au cas où le groupe était en pause).
  /// 2. Attente adaptative jusqu'à [timeout].
  /// 3. SIGKILL si le groupe survit après expiration du délai.
  @override
  Future<void> terminateGroup(
    int pgid,
    Duration timeout, {
    bool tree = false,
  }) async {
    bool groupAlive(int pgid) => this.groupAlive(pgid, tree: tree);
    if (!groupAlive(pgid)) {
      Log.process.info(
        'terminate ${tree ? 'tree' : 'group'} $pgid: already gone',
      );
      return;
    }
    Log.process.info(
      'terminate ${tree ? 'tree' : 'group'} $pgid (timeout ${timeout.inMilliseconds} ms)',
    );
    final terminating = Stopwatch()..start();

    // 1. Demande de terminaison propre
    final termSent = term(pgid, tree: tree);
    if (!termSent && groupAlive(pgid)) {
      throw StateError('Could not send SIGTERM to process group $pgid');
    }
    // Réveille obligatoirement les processus suspendus (SIGSTOP)
    final continued = continueGroup(pgid, tree: tree);
    if (!continued && groupAlive(pgid)) {
      throw StateError('Could not send SIGCONT to process group $pgid');
    }

    // 2. Attente adaptative basée sur une horloge monotone
    final stopwatch = Stopwatch()..start();
    var pollDelayMs = 20;

    while (stopwatch.elapsed < timeout) {
      if (!groupAlive(pgid)) {
        Log.process.info(
          'group $pgid exited after SIGTERM (${terminating.elapsedMilliseconds} ms)',
        );
        return;
      }

      await Future<void>.delayed(Duration(milliseconds: pollDelayMs));
      if (pollDelayMs < 100) pollDelayMs = (pollDelayMs * 2).clamp(20, 100);
    }

    // 3. Secours forcé : SIGKILL immédiat si le groupe résiste
    if (groupAlive(pgid)) {
      Log.process.warning(
        'group $pgid survived SIGTERM for ${timeout.inMilliseconds} ms: SIGKILL',
      );
      if (!kill(pgid, tree: tree) && groupAlive(pgid)) {
        throw StateError('Could not send SIGKILL to process group $pgid');
      }

      for (var i = 0; i < 15 && groupAlive(pgid); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
    }
    if (groupAlive(pgid)) {
      throw StateError('Process group $pgid survived termination timeout');
    }
    Log.process.info(
      'group $pgid gone after SIGKILL (${terminating.elapsedMilliseconds} ms)',
    );
  }

  // --- Steam games ---------------------------------------------------------

  Future<ProcessLaunch> _launchSteamGame(
    ApplicationLaunchSpec spec,
    int appId,
    bool Function()? isCancelled,
  ) async {
    // A client on another display (KDE's, in Desktop mode) would receive the
    // URL and open the game where the launcher's compositor cannot see it.
    final display = _environment['DISPLAY'];
    Log.process.info(
      'steam game $appId: handing ${spec.executable} to the client '
      '(DISPLAY=${display ?? '-'}, timeout ${steamStartTimeout.inSeconds} s)',
    );
    if (steamClientDisplays().any((other) => other != display)) {
      Log.process.warning(
        'steam game $appId: client runs on another DISPLAY, refusing',
      );
      throw const ProcessLaunchException(steamElsewhereMessage);
    }
    try {
      await _detached(spec.executable, spec.arguments, spec.cwd);
    } on ProcessException catch (e) {
      Log.process.severe('steam game $appId: cannot start the client', e);
      throw const ProcessLaunchException(steamFailedMessage);
    }
    final waiting = Stopwatch()..start();
    final deadline = DateTime.now().add(steamStartTimeout);
    while (true) {
      if (isCancelled?.call() ?? false) {
        Log.process.info(
          'steam game $appId: wait cancelled after ${waiting.elapsedMilliseconds} ms',
        );
        throw const ProcessLaunchCancelledException();
      }
      final root = steamGameRoot(appId);
      if (root != null) {
        Log.process.info(
          'steam game $appId: reaper pid=$root found after '
          '${waiting.elapsedMilliseconds} ms, following its tree',
        );
        return ProcessLaunch(
          process: _TreeHandle(
            root,
            () => groupAlive(root, tree: true),
            pollInterval,
          ),
          pid: root,
          pgid: root,
          startTimeTicks: _stat(root)?.startTime,
          tree: true,
        );
      }
      if (!DateTime.now().isBefore(deadline)) {
        Log.process.severe(
          'steam game $appId: no reaper after ${steamStartTimeout.inSeconds} s',
        );
        throw const ProcessLaunchException(steamFailedMessage);
      }
      await Future<void>.delayed(pollInterval);
    }
  }

  /// English, translated by the UI (`AppStrings`).
  static const steamElsewhereMessage =
      'Steam is open on the desktop: close it to launch this game.';
  static const steamFailedMessage = 'Steam did not start the game.';

  /// `DISPLAY` of each running Steam client (`…/Steam/…/steam`).
  Iterable<String?> steamClientDisplays() sync* {
    for (final pid in _pids()) {
      try {
        final argv0 = File(
          '$_procRoot/$pid/cmdline',
        ).readAsStringSync().split('\u0000').first;
        if (!argv0.contains('/Steam/') || argv0.split('/').last != 'steam') {
          continue;
        }
        final environ = File(
          '$_procRoot/$pid/environ',
        ).readAsStringSync().split('\u0000');
        final entry = environ.where((e) => e.startsWith('DISPLAY='));
        yield entry.isEmpty ? null : entry.first.substring('DISPLAY='.length);
      } catch (_) {
        continue;
      }
    }
  }

  /// The reaper running Steam game [appId]
  /// (`reaper SteamLaunch AppId=<id> -- …`), or null.
  int? steamGameRoot(int appId) {
    final wanted = 'AppId=$appId';
    int? found;
    for (final pid in _pids()) {
      final List<String> argv;
      try {
        argv = File(
          '$_procRoot/$pid/cmdline',
        ).readAsStringSync().split('\u0000');
      } catch (_) {
        continue;
      }
      if (argv.isEmpty || argv.first.split('/').last != 'reaper') continue;
      if (!argv.contains('SteamLaunch') || !argv.contains(wanted)) continue;
      if (found == null || pid < found) found = pid;
    }
    return found;
  }

  @override
  Set<int> windowPids(int pgid, {bool tree = false}) {
    final host = groupPids(pgid, tree: tree);
    return {
      ...host,
      for (final pid in host)
        if (_innerPid(pid) case final inner?) inner,
    };
  }

  /// Last field of `NSpid:` in `/proc/<pid>/status`: the pid in the innermost
  /// namespace; null when the process is not in a nested one.
  int? _innerPid(int pid) {
    try {
      for (final line in File('$_procRoot/$pid/status').readAsLinesSync()) {
        if (!line.startsWith('NSpid:')) continue;
        final ids = line.substring(6).trim().split(RegExp(r'\s+'));
        return ids.length > 1 ? int.tryParse(ids.last) : null;
      }
    } catch (_) {}
    return null;
  }

  /// [root] and all its descendants.
  Set<int> _treePids(int root) {
    final children = <int, List<int>>{};
    for (final pid in _pids()) {
      final parent = _stat(pid)?.parent;
      if (parent != null) (children[parent] ??= []).add(pid);
    }
    final tree = <int>{};
    final pending = [root];
    while (pending.isNotEmpty) {
      final pid = pending.removeLast();
      if (tree.add(pid)) pending.addAll(children[pid] ?? const []);
    }
    return tree;
  }

  /// Sends [signal] to every process of the tree. A second pass catches a
  /// child forked during the first. True when the root got the signal.
  bool _signalTree(int root, int signal) {
    if (root <= 1) {
      throw ArgumentError.value(root, 'root', 'Refusing to signal pid <= 1.');
    }
    final signalled = <int>{};
    var rootSignalled = false;
    for (var pass = 0; pass < 2; pass++) {
      for (final pid in _treePids(root).difference(signalled)) {
        signalled.add(pid);
        final ok = _signals.sendToPid(pid, signal);
        if (pid == root) rootSignalled = ok;
      }
    }
    return rootSignalled;
  }

  Iterable<int> _pids() sync* {
    final List<FileSystemEntity> entries;
    try {
      entries = Directory(_procRoot).listSync();
    } catch (_) {
      return;
    }
    for (final entry in entries) {
      final pid = int.tryParse(entry.path.split('/').last);
      if (pid != null) yield pid;
    }
  }

  ({int parent, int pgid, int? startTime})? _stat(int pid) {
    try {
      return _parseStat(File('$_procRoot/$pid/stat').readAsStringSync());
    } catch (_) {
      return null;
    }
  }
}

/// Parse `/proc/<pid>/stat`. Le nom de commande peut contenir espaces et
/// parenthèses : on repart de la dernière `)`. Le suffixe commence au champ 3
/// (état) : ppid = index 1, pgrp = index 2, starttime (champ 22) = index 19.
({int parent, int pgid, int? startTime})? _parseStat(String content) {
  final closeIndex = content.lastIndexOf(')');
  if (closeIndex < 0 || closeIndex + 2 > content.length) return null;
  final fields = content.substring(closeIndex + 2).trim().split(' ');
  if (fields.length < 3) return null;
  final parent = int.tryParse(fields[1]);
  final pgid = int.tryParse(fields[2]);
  if (parent == null || pgid == null) return null;
  return (
    parent: parent,
    pgid: pgid,
    startTime: fields.length > 19 ? int.tryParse(fields[19]) : null,
  );
}

/// Exit of a process tree the launcher did not spawn: polled, since only
/// the tree's parent can wait for it.
class _TreeHandle implements ProcessHandle {
  _TreeHandle(this.pid, this._alive, this._interval);

  @override
  final int pid;
  final bool Function() _alive;
  final Duration _interval;

  @override
  late final Future<int> exitCode = _wait();

  Future<int> _wait() async {
    while (_alive()) {
      await Future<void>.delayed(_interval);
    }
    return 0;
  }
}
