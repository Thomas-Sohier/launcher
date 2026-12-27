// Layer 4 — Linux implementation of [ProcessPort] (§6.1, §11).
//
// Each app is launched in its *own process group* so lifecycle signals reach
// all of it. We achieve this with `setsid`, which puts the program in a new
// session (and thus a new process group whose leader is the program itself).
// Because Dart's child is not a process-group leader, `setsid` execs in place
// rather than forking, so the returned PID *is* the program's PID.
//
// Steam games are started by the Steam client: see [SteamGameLauncher].

import 'dart:async';
import 'dart:io';

import 'package:launcher_linux_ffi/posix_signals.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/lifecycle/linux/app_cgroups.dart';
import 'package:switch_launcher/src/lifecycle/linux/exit_watcher.dart';
import 'package:switch_launcher/src/lifecycle/linux/proc_fs.dart';
import 'package:switch_launcher/src/lifecycle/linux/process_control.dart';
import 'package:switch_launcher/src/lifecycle/linux/steam_game_launcher.dart';
import 'package:switch_launcher/src/lifecycle/linux/steam_launch_options.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class LinuxProcess implements ProcessPort {
  /// [environment] : celui du launcher (`DISPLAY` pour les jeux Steam).
  /// [scopes] donne à chaque application son cgroup ; sans lui, elle est
  /// contrôlée par signaux. [waitExit] remplace l'attente du noyau dans les tests.
  /// [closeSteamAfterGame] est lu à la fin de chaque jeu Steam.
  /// [steamOptions] règle les options de lancement des jeux Steam ; sans lui,
  /// elles restent telles quelles.
  factory LinuxProcess({
    required Map<String, String> environment,
    ProcFs proc = const ProcFs(),
    PosixSignals? signals,
    DetachedStarter startDetached = _startDetached,
    Duration steamStartTimeout = const Duration(minutes: 3),
    Duration pollInterval = const Duration(milliseconds: 250),
    ExitWait? waitExit,
    ScopeManager? scopes,
    String cgroupRoot = '/sys/fs/cgroup',
    bool Function() closeSteamAfterGame = _keepSteamOpen,
    Timer Function(Duration, void Function()) createTimer = Timer.new,
    SteamLaunchOptions? steamOptions,
  }) {
    final cgroups = AppCgroups(proc: proc, scopes: scopes, root: cgroupRoot);
    final control = ProcessControl(
      proc: proc,
      cgroups: cgroups,
      signals: signals,
    );
    final exits = ExitWatcher(
      control: control,
      pollInterval: pollInterval,
      wait: waitExit,
    );
    return LinuxProcess._(
      proc,
      cgroups,
      control,
      exits,
      SteamGameLauncher(
        proc: proc,
        startDetached: startDetached,
        exited: exits.exited,
        display: environment['DISPLAY'],
        startTimeout: steamStartTimeout,
        pollInterval: pollInterval,
        closeAfterGame: closeSteamAfterGame,
        createTimer: createTimer,
        options: steamOptions,
      ),
    );
  }

  const LinuxProcess._(
    this._proc,
    this._cgroups,
    this._control,
    this._exits,
    this._steam,
  );

  static bool _keepSteamOpen() => false;

  final ProcFs _proc;
  final AppCgroups _cgroups;
  final ProcessControl _control;
  final ExitWatcher _exits;
  final SteamGameLauncher _steam;

  @override
  Future<ProcessLaunch> launch(
    CatalogApplication application, {
    bool Function()? isCancelled,
  }) async {
    final spec = application.launchSpec;
    final steamAppId = spec.steamAppId;
    final launch = spec.steamClient
        ? await _steam.openClient(spec, isCancelled: isCancelled)
        : steamAppId == null
        ? await _spawn(application.id, spec)
        : await _steam.launch(spec, steamAppId, isCancelled: isCancelled);
    // `flatpak run` moves itself to a scope of its own. The application does
    // not wait for the move: until then, signals reach it.
    if (spec.executable.split('/').last != 'flatpak') {
      unawaited(_cgroups.adopt(launch.scope, launch.startTimeTicks));
    }
    return launch;
  }

  Future<ProcessLaunch> _spawn(String id, ApplicationLaunchSpec spec) async {
    final overrides = spec.environment.keys;
    Log.process.info(
      'launch "$id": setsid ${_argv(spec.executable, spec.arguments)} '
      '(cwd ${spec.cwd ?? '-'}, env overrides: '
      '${overrides.isEmpty ? 'none' : overrides.join(',')}, tree=${spec.processTree})',
    );
    final process = await Process.start(
      'setsid',
      ['--', spec.executable, ...spec.arguments],
      workingDirectory: spec.cwd,
      environment: spec.environment,
      mode: ProcessStartMode.inheritStdio,
    );
    final pid = process.pid;
    final startTimeTicks = (await _awaitOwnGroup(pid))?.startTime;
    Log.process.info('spawned "$id": pid=$pid startTime=$startTimeTicks');
    return ProcessLaunch(
      process: _SpawnedProcess(process),
      // setsid makes the child its own group leader: pgid == pid.
      scope: spec.processTree
          ? ProcessScope.tree(pid)
          : ProcessScope.group(pid),
      startTimeTicks: startTimeTicks,
    );
  }

  /// Right after the fork the child may not have called setsid() yet: its
  /// stat still shows the launcher's group. Wait until it leads its own
  /// group, or the launcher would follow (and later signal) itself.
  Future<ProcStat?> _awaitOwnGroup(int pid) async {
    final waiting = Stopwatch()..start();
    var stat = _proc.stat(pid);
    while (stat != null &&
        stat.pgid != pid &&
        waiting.elapsed < const Duration(seconds: 1)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      stat = _proc.stat(pid);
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
    return stat;
  }

  @override
  bool pause(ProcessScope scope) => _control.pause(scope);

  @override
  bool resume(ProcessScope scope) => _control.resume(scope);

  @override
  bool isAlive(ProcessScope scope) => _control.isAlive(scope);

  @override
  Future<void> exited(ProcessScope scope) => _exits.exited(scope);

  @override
  Future<void> dispose() {
    _steam.dispose();
    return _exits.dispose();
  }

  @override
  Set<int> windowPids(ProcessScope scope) {
    final members = _control.allMembers(scope);
    return {...members, ...members.map(_proc.namespacedPid).nonNulls};
  }

  @override
  Future<void> terminate(ProcessScope scope, Duration timeout) async {
    await _steam.quitClient(scope);
    await _control.terminate(scope, timeout);
  }

  @override
  bool matches(ProcessIdentity identity) {
    if (!_control.contains(identity.scope, identity.pid)) return false;
    final expected = identity.startTimeTicks;
    return expected == null || _proc.stat(identity.pid)?.startTime == expected;
  }
}

class _SpawnedProcess implements ProcessHandle {
  const _SpawnedProcess(this._process);

  final Process _process;

  @override
  int get pid => _process.pid;

  @override
  Future<int> get exitCode => _process.exitCode;
}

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
