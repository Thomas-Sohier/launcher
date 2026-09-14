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

import 'package:switch_launcher/src/catalog/catalog_application.dart';

class LaunchResult {
  const LaunchResult({
    required this.process,
    required this.pid,
    required this.pgid,
  });

  final Process process;
  final int pid;
  final int pgid;
}

class ProcessLauncher {
  ProcessLauncher({PosixSignals? signals})
      : _signals = signals ?? PosixSignals.instance;

  final PosixSignals _signals;

  /// Lance [entry] dans sa propre session et son propre groupe de processus via `setsid`.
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

    return LaunchResult(process: process, pid: pid, pgid: pgid);
  }

  /// Extrait le champ 5 (pgrp) depuis /proc/<pid>/stat de manière asynchrone.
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

  bool stop(int pgid) => _signals.stopGroup(pgid);
  bool cont(int pgid) => _signals.contGroup(pgid);
  bool term(int pgid) => _signals.termGroup(pgid);
  bool kill(int pgid) => _signals.killGroup(pgid);
  bool groupAlive(int pgid) => _signals.groupAlive(pgid);

  /// Arrêt gracieux avec secours forcé (§6.9) :
  /// 1. SIGTERM + SIGCONT (au cas où le groupe était en pause).
  /// 2. Attente adaptative jusqu'à [timeout].
  /// 3. SIGKILL si le groupe survit après expiration du délai.
  Future<void> terminateGroup(int pgid, Duration timeout) async {
    if (!groupAlive(pgid)) return;

    // 1. Demande de terminaison propre
    term(pgid);
    // Réveille obligatoirement les processus suspendus (SIGSTOP)
    cont(pgid);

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
      kill(pgid);

      for (var i = 0; i < 15 && groupAlive(pgid); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
    }
  }
}
