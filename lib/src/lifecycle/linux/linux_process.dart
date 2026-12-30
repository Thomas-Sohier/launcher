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

import 'package:flutter/foundation.dart';
import 'package:launcher_linux_ffi/posix_signals.dart';
import 'package:path/path.dart' as p;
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

/// Starts a child process (default: [Process.start]). Injectable for tests.
typedef ProcessStarter =
    Future<ProcessHandle> Function(
      String executable,
      List<String> arguments, {
      String? workingDirectory,
      Map<String, String>? environment,
    });

/// Checks whether `systemd-run` is available. Injectable for tests.
typedef SystemdRunProbe = Future<bool> Function();

/// Builds the fixed argv for `systemd-run --user --scope` (no shell).
@visibleForTesting
List<String> buildSystemdRunScopeArgs({
  required String unit,
  required ApplicationLaunchSpec spec,
  String? boundTo,
  int? memoryHighBytes,
}) => [
  '--user',
  '--scope',
  '--quiet',
  '--collect',
  '--unit=$unit',
  '--slice=app.slice',
  '--property=Delegate=yes',
  '--property=OOMPolicy=kill',
  '--property=TimeoutStopSec=5s',
  if (boundTo != null) ...[
    '--property=BindsTo=$boundTo',
    '--property=After=$boundTo',
  ],
  if (memoryHighBytes != null) '--property=MemoryHigh=$memoryHighBytes',
  '--',
  spec.executable,
  ...spec.arguments,
];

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
    ProcessStarter startProcess = _startProcess,
    DetachedStarter startDetached = _startDetached,
    SystemdRunProbe? hasSystemdRun,
    int? totalRamBytes,
    Future<int?> Function()? readTotalRamBytes,
    Duration steamStartTimeout = const Duration(minutes: 3),
    Duration pollInterval = const Duration(milliseconds: 250),
    ExitWait? waitExit,
    ScopeManager? scopes,
    String cgroupRoot = '/sys/fs/cgroup',
    bool Function() closeSteamAfterGame = _keepSteamOpen,
    Timer Function(Duration, void Function()) createTimer = Timer.new,
    SteamLaunchOptions? steamOptions,
  }) {
    final ramReader = totalRamBytes != null
        ? () async => totalRamBytes
        : readTotalRamBytes;
    final cgroups = AppCgroups(
      proc: proc,
      scopes: scopes,
      root: cgroupRoot,
      readTotalRamBytes: ramReader,
    );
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
      startProcess,
      hasSystemdRun ?? _defaultHasSystemdRun,
      scopes != null,
    );
  }

  LinuxProcess._(
    this._proc,
    this._cgroups,
    this._control,
    this._exits,
    this._steam,
    this._startProcessFn,
    this._hasSystemdRun,
    this._hasScopes,
  );

  static bool _keepSteamOpen() => false;

  final ProcFs _proc;
  final AppCgroups _cgroups;
  final ProcessControl _control;
  final ExitWatcher _exits;
  final SteamGameLauncher _steam;
  final ProcessStarter _startProcessFn;
  final SystemdRunProbe _hasSystemdRun;
  final bool _hasScopes;

  Future<bool>? _systemdRunAvailable;
  int _launchNonce = 0;

  @override
  Future<ProcessLaunch> launch(
    CatalogApplication application, {
    bool Function()? isCancelled,
  }) async {
    final spec = application.launchSpec;
    final steamAppId = spec.steamAppId;
    final bool alreadyInScope;
    final ProcessLaunch launch;
    if (spec.steamClient) {
      launch = await _steam.openClient(spec, isCancelled: isCancelled);
      alreadyInScope = false;
    } else if (steamAppId != null) {
      launch = await _steam.launch(spec, steamAppId, isCancelled: isCancelled);
      alreadyInScope = false;
    } else {
      final spawned = await _spawn(application.id, spec);
      launch = spawned.launch;
      alreadyInScope = spawned.inScope;
    }
    // `flatpak run` moves itself to a scope of its own. A synchronous
    // `systemd-run --scope` launch is already inside its scope.
    if (!alreadyInScope && p.basename(spec.executable) != 'flatpak') {
      unawaited(_cgroups.adopt(launch.scope, launch.startTimeTicks));
    }
    return launch;
  }

  Future<bool> _canUseSystemdRun() => _systemdRunAvailable ??= _hasSystemdRun();

  Future<({ProcessLaunch launch, bool inScope})> _spawn(
    String id,
    ApplicationLaunchSpec spec,
  ) async {
    final overrides = spec.environment.keys;
    final envSummary = overrides.isEmpty ? 'none' : overrides.join(',');
    final isFlatpak = p.basename(spec.executable) == 'flatpak';

    if (!isFlatpak && _hasScopes && await _canUseSystemdRun()) {
      final nonce = DateTime.now().microsecondsSinceEpoch + (++_launchNonce);
      final unit = _cgroups.unitNameForLaunch(id, nonce);
      final boundTo = _cgroups.launcherUnit();
      final memoryHigh = await _cgroups.memoryHighBytes();
      final args = buildSystemdRunScopeArgs(
        unit: unit,
        spec: spec,
        boundTo: boundTo,
        memoryHighBytes: memoryHigh,
      );
      Log.process.info(
        'launch "$id": systemd-run --scope $unit '
        '${_argv(spec.executable, spec.arguments)} '
        '(cwd ${spec.cwd ?? '-'}, env overrides: $envSummary)',
      );
      try {
        final process = await _startProcessFn(
          'systemd-run',
          args,
          workingDirectory: spec.cwd,
          environment: spec.environment,
        );
        final pid = process.pid;
        final startTimeTicks = _proc.stat(pid)?.startTime;
        Log.process.info(
          'spawned "$id" in $unit: pid=$pid startTime=$startTimeTicks',
        );
        return (
          launch: ProcessLaunch(
            process: process,
            scope: ProcessScope.tree(pid),
            startTimeTicks: startTimeTicks,
          ),
          inScope: true,
        );
      } on ProcessException catch (e) {
        Log.process.warning(
          'systemd-run failed for "$id", falling back to setsid: $e',
        );
      }
    }

    Log.process.info(
      'launch "$id": setsid ${_argv(spec.executable, spec.arguments)} '
      '(cwd ${spec.cwd ?? '-'}, env overrides: $envSummary, '
      'tree=${spec.processTree})',
    );
    final process = await _startProcessFn(
      'setsid',
      ['--', spec.executable, ...spec.arguments],
      workingDirectory: spec.cwd,
      environment: spec.environment,
    );
    final pid = process.pid;
    final startTimeTicks = (await _awaitOwnGroup(pid))?.startTime;
    Log.process.info('spawned "$id": pid=$pid startTime=$startTimeTicks');
    return (
      launch: ProcessLaunch(
        process: process,
        // setsid makes the child its own group leader: pgid == pid.
        scope: spec.processTree
            ? ProcessScope.tree(pid)
            : ProcessScope.group(pid),
        startTimeTicks: startTimeTicks,
      ),
      inScope: false,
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
  Future<int> cleanupOrphanScopes() => _cgroups.cleanupOrphanScopes();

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

Future<ProcessHandle> _startProcess(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
  Map<String, String>? environment,
}) async {
  final process = await Process.start(
    executable,
    arguments,
    workingDirectory: workingDirectory,
    environment: environment,
    mode: ProcessStartMode.inheritStdio,
  );
  return _SpawnedProcess(process);
}

Future<bool> _defaultHasSystemdRun() async {
  try {
    final result = await Process.run('systemd-run', const ['--version']);
    return result.exitCode == 0;
  } on ProcessException {
    return false;
  }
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
