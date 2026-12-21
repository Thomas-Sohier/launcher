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
  await Process.start(
    'setsid',
    ['--', executable, ...arguments],
    workingDirectory: cwd,
    mode: ProcessStartMode.detached,
  );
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
  Future<LaunchResult> launch(CatalogApplication application) async {
    final spec = application.launchSpec;
    final steamAppId = spec.steamAppId;
    if (steamAppId != null) return _launchSteamGame(spec, steamAppId);
    final args = <String>['--', spec.executable, ...spec.arguments];

    final process = await Process.start(
      'setsid',
      args,
      workingDirectory: spec.cwd,
      environment: spec.environment,
      mode: ProcessStartMode.inheritStdio,
    );

    final pid = process.pid;
    final pgid = await _readPgid(pid) ?? pid;
    final startTimeTicks = await _readStartTime(pid);

    return ProcessLaunch(
      process: _DartProcessHandle(process),
      pid: pid,
      pgid: pgid,
      startTimeTicks: startTimeTicks,
      tree: spec.processTree,
    );
  }

  /// Extrait le champ 5 (pgrp) depuis /proc/<pid>/stat de manière asynchrone.
  static Future<int?> _readStartTime(int pid) async {
    try {
      final stat = await File('/proc/$pid/stat').readAsString();
      final closeIndex = stat.lastIndexOf(')');
      if (closeIndex < 0) return null;
      final fields = stat.substring(closeIndex + 2).split(' ');
      // The suffix starts at field 3 (state), so field 22 is index 19.
      return fields.length > 19 ? int.tryParse(fields[19]) : null;
    } catch (_) {
      return null;
    }
  }

  static Future<int?> _readPgid(int pid) async {
    try {
      final file = File('/proc/$pid/stat');
      if (!await file.exists()) return null;

      final stat = await file.readAsString();
      final closeIndex = stat.lastIndexOf(')');
      if (closeIndex < 0) return null;

      final fields = stat.substring(closeIndex + 2).split(' ');
      if (fields.length > 2) {
        return int.tryParse(fields[2]);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // --- Primitives de signaux déléguées à PosixSignals ---

  @override
  bool stopGroup(int pgid, {bool tree = false}) =>
      tree ? _signalTree(pgid, Signals.sigstop) : _signals.stopGroup(pgid);

  @override
  bool continueGroup(int pgid, {bool tree = false}) =>
      tree ? _signalTree(pgid, Signals.sigcont) : _signals.contGroup(pgid);

  bool term(int pgid, {bool tree = false}) =>
      tree ? _signalTree(pgid, Signals.sigterm) : _signals.termGroup(pgid);
  bool kill(int pgid, {bool tree = false}) =>
      tree ? _signalTree(pgid, Signals.sigkill) : _signals.killGroup(pgid);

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
    try {
      final stat = File('/proc/${record.pid}/stat').readAsStringSync();
      final closeIndex = stat.lastIndexOf(')');
      if (closeIndex < 0) return false;
      final fields = stat.substring(closeIndex + 2).split(' ');
      return fields.length > 19 && int.tryParse(fields[19]) == expected;
    } catch (_) {
      return false;
    }
  }

  @override
  bool pidInGroup(int pid, int pgid, {bool tree = false}) {
    if (tree) return _treePids(pgid).contains(pid);
    try {
      final stat = File('/proc/$pid/stat').readAsStringSync();
      final closeIndex = stat.lastIndexOf(')');
      if (closeIndex < 0) return false;
      final fields = stat.substring(closeIndex + 2).split(' ');
      return int.tryParse(fields[2]) == pgid;
    } catch (_) {
      return false;
    }
  }

  @override
  Set<int> groupPids(int pgid, {bool tree = false}) {
    if (tree) return _treePids(pgid);
    final pids = <int>{};
    final proc = Directory('/proc');
    if (!proc.existsSync()) return pids;

    for (final ent in proc.listSync()) {
      final pid = int.tryParse(ent.path.split('/').last);
      if (pid != null && pidInGroup(pid, pgid)) pids.add(pid);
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
    if (!groupAlive(pgid)) return;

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
      if (!groupAlive(pgid)) return;

      await Future<void>.delayed(Duration(milliseconds: pollDelayMs));
      if (pollDelayMs < 100) pollDelayMs = (pollDelayMs * 2).clamp(20, 100);
    }

    // 3. Secours forcé : SIGKILL immédiat si le groupe résiste
    if (groupAlive(pgid)) {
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
  }

  // --- Steam games ---------------------------------------------------------

  Future<ProcessLaunch> _launchSteamGame(
    ApplicationLaunchSpec spec,
    int appId,
  ) async {
    // A client on another display (KDE's, in Desktop mode) would receive the
    // URL and open the game where the launcher's compositor cannot see it.
    final display = _environment['DISPLAY'];
    if (steamClientDisplays().any((other) => other != display)) {
      throw const ProcessLaunchException(steamElsewhereMessage);
    }
    try {
      await _detached(spec.executable, spec.arguments, spec.cwd);
    } on ProcessException {
      throw const ProcessLaunchException(steamFailedMessage);
    }
    final deadline = DateTime.now().add(steamStartTimeout);
    while (true) {
      final root = steamGameRoot(appId);
      if (root != null) {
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

  ({int parent, int? startTime})? _stat(int pid) {
    try {
      final stat = File('$_procRoot/$pid/stat').readAsStringSync();
      final fields = stat.substring(stat.lastIndexOf(')') + 2).split(' ');
      final parent = int.tryParse(fields[1]);
      if (parent == null) return null;
      return (
        parent: parent,
        startTime: fields.length > 19 ? int.tryParse(fields[19]) : null,
      );
    } catch (_) {
      return null;
    }
  }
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
