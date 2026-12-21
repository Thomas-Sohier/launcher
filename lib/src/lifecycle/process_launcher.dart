// Layer 4 — process spawning & group control (§6.1, §11).
//
// Each app is launched in its *own process group* so lifecycle signals reach
// the whole tree (§6.1). We achieve this with `setsid`, which puts the program
// in a new session (and thus a new process group whose leader is the program
// itself). Because Dart's child is not a process-group leader, `setsid` execs
// in place rather than forking, so the returned PID *is* the program's PID.
// To be robust regardless, we read the real PGID back from /proc/<pid>/stat.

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

class ProcessLauncher implements ProcessPort, ProcessIdentityPort {
  ProcessLauncher({PosixSignals? signals}) : _injectedSignals = signals;

  final PosixSignals? _injectedSignals;

  /// Résolu à l'usage : construire un lanceur ne touche pas à la FFI POSIX,
  /// donc reste possible hors Linux (tests, repli).
  PosixSignals get _signals => _injectedSignals ?? PosixSignals.instance;

  /// Lance [entry] dans sa propre session et son propre groupe de processus via `setsid`.
  @override
  Future<LaunchResult> launch(CatalogApplication application) async {
    final spec = application.launchSpec;
    final args = <String>['--', spec.executable, ...spec.arguments];

    final process = await Process.start(
      'setsid',
      args,
      workingDirectory: spec.cwd,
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
  bool stopGroup(int pgid) => _signals.stopGroup(pgid);

  @override
  bool continueGroup(int pgid) => _signals.contGroup(pgid);

  bool term(int pgid) => _signals.termGroup(pgid);
  bool kill(int pgid) => _signals.killGroup(pgid);

  @override
  bool groupAlive(int pgid) => _signals.groupAlive(pgid);

  @override
  bool identityMatches(PausedSessionRecord record) {
    if (!pidInGroup(record.pid, record.pgid)) return false;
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
  bool pidInGroup(int pid, int pgid) {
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
  Set<int> groupPids(int pgid) {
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
  Future<void> terminateGroup(int pgid, Duration timeout) async {
    if (!groupAlive(pgid)) return;

    // 1. Demande de terminaison propre
    final termSent = term(pgid);
    if (!termSent && groupAlive(pgid)) {
      throw StateError('Could not send SIGTERM to process group $pgid');
    }
    // Réveille obligatoirement les processus suspendus (SIGSTOP)
    final continued = continueGroup(pgid);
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
      if (!kill(pgid) && groupAlive(pgid)) {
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
}
