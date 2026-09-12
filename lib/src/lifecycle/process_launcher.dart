// Layer 4 — process spawning & group control (§6.1, §11).
//
// Each app is launched in its *own process group* so lifecycle signals reach
// the whole tree (§6.1). We achieve this with `setsid`, which puts the program
// in a new session (and thus a new process group whose leader is the program
// itself). Because Dart's child is not a process-group leader, `setsid` execs
// in place rather than forking, so the returned PID *is* the program's PID.
// To be robust regardless, we read the real PGID back from /proc/<pid>/stat.
//
// No implicit shell (§11): `exec` and `args` are passed as separate argv
// entries to `setsid --`, never through `sh -c`.

import 'dart:io';

import '../config/config_model.dart';
import '../ffi/posix_signals.dart';

class LaunchResult {
  LaunchResult({required this.process, required this.pid, required this.pgid});
  final Process process;
  final int pid;
  final int pgid;
}

class ProcessLauncher {
  ProcessLauncher({PosixSignals? signals})
      : _signals = signals ?? PosixSignals();

  final PosixSignals _signals;

  /// Spawns [entry] in a fresh process group.
  Future<LaunchResult> launch(MenuEntry entry) async {
    final args = <String>['--', entry.exec, ...entry.args];
    final process = await Process.start(
      'setsid',
      args,
      workingDirectory: entry.cwd,
      // Inherit stdio into the session's journal; the launcher itself is under
      // systemd --user so this lands in the journal (§9, §5 robustness).
      mode: ProcessStartMode.inheritStdio,
    );
    final pid = process.pid;
    final pgid = _readPgid(pid) ?? pid;
    return LaunchResult(process: process, pid: pid, pgid: pgid);
  }

  /// Reads field 5 (pgrp) from /proc/<pid>/stat. The `comm` field (2) can
  /// contain spaces and parentheses, so we split after the final ')'.
  static int? _readPgid(int pid) {
    try {
      final stat = File('/proc/$pid/stat').readAsStringSync();
      final close = stat.lastIndexOf(')');
      if (close < 0) return null;
      final rest = stat.substring(close + 2).split(' ');
      // rest[0] = state, rest[1] = ppid, rest[2] = pgrp
      return int.tryParse(rest[2]);
    } on FileSystemException {
      return null; // process already gone
    }
  }

  bool stop(int pgid) => _signals.stopGroup(pgid);
  bool cont(int pgid) => _signals.contGroup(pgid);
  bool term(int pgid) => _signals.termGroup(pgid);
  bool kill(int pgid) => _signals.killGroup(pgid);
  bool groupAlive(int pgid) => _signals.groupAlive(pgid);

  /// Graceful shutdown of a group: SIGTERM, wait up to [timeout], SIGKILL if
  /// the group survives, then confirm disappearance (§6.9).
  Future<void> terminateGroup(int pgid, Duration timeout) async {
    if (!groupAlive(pgid)) return;
    term(pgid);
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (!groupAlive(pgid)) return;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (groupAlive(pgid)) {
      kill(pgid);
      // Give the kernel a moment to reap.
      for (var i = 0; i < 20 && groupAlive(pgid); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  }
}
