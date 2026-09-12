// Layer 0 — POSIX signal primitives via dart:ffi.
//
// The lifecycle manager (§6) needs to send SIGSTOP / SIGCONT / SIGTERM /
// SIGKILL to the *process group* of a launched application, not just to a
// single PID. Dart's `Process.killPid` only targets one PID, so we bind the
// libc `kill(2)` syscall directly and call it with a negative PID, which POSIX
// interprets as "deliver to every process in the group |pid|".
//
// See spec §6.1 and Annexe B ("FFI kill(2) pour les signaux de groupe").

import 'dart:ffi' as ffi;
import 'dart:io';

/// Linux/x86-64 signal numbers. These are stable in the Linux ABI.
class Signals {
  static const int sigkill = 9;
  static const int sigterm = 15;
  static const int sigcont = 18;
  static const int sigstop = 19;

  const Signals._();
}

// int kill(pid_t pid, int sig);
typedef _KillNative = ffi.Int32 Function(ffi.Int32 pid, ffi.Int32 sig);
typedef _KillDart = int Function(int pid, int sig);

// int killpg(int pgrp, int sig);
typedef _KillpgNative = ffi.Int32 Function(ffi.Int32 pgrp, ffi.Int32 sig);
typedef _KillpgDart = int Function(int pgrp, int sig);

/// Thin wrapper over the libc process-signalling syscalls.
///
/// Linux-only by design: the whole launcher targets Debian 12 / Sway.
class PosixSignals {
  PosixSignals._(this._kill, this._killpg);

  final _KillDart _kill;
  final _KillpgDart _killpg;

  static PosixSignals? _instance;

  /// Resolves the symbols from the already-loaded libc.
  factory PosixSignals() {
    final existing = _instance;
    if (existing != null) return existing;

    if (!Platform.isLinux) {
      throw UnsupportedError('PosixSignals is only supported on Linux.');
    }

    final libc = ffi.DynamicLibrary.process();
    final kill = libc.lookupFunction<_KillNative, _KillDart>('kill');
    final killpg = libc.lookupFunction<_KillpgNative, _KillpgDart>('killpg');
    return _instance = PosixSignals._(kill, killpg);
  }

  /// Sends [sig] to a single process. Returns true on success.
  bool sendToPid(int pid, int sig) => _kill(pid, sig) == 0;

  /// Sends [sig] to the whole process group [pgid].
  ///
  /// Implemented as `kill(-pgid, sig)` for the widest portability; `killpg`
  /// is available as a fallback.
  bool sendToGroup(int pgid, int sig) {
    if (pgid <= 1) {
      // Guard against catastrophic targets: 0 = our own group, 1 = init,
      // negative would be nonsense here.
      throw ArgumentError.value(pgid, 'pgid', 'refusing unsafe process group');
    }
    final r = _kill(-pgid, sig);
    if (r == 0) return true;
    return _killpg(pgid, sig) == 0;
  }

  /// True if the process group still has at least one live member.
  ///
  /// `kill(-pgid, 0)` performs no delivery but validates existence/permission:
  /// returns 0 while the group exists, -1 (ESRCH) once it is fully gone.
  bool groupAlive(int pgid) {
    if (pgid <= 1) return false;
    return _kill(-pgid, 0) == 0;
  }

  // Convenience helpers used by the lifecycle FSM.
  bool stopGroup(int pgid) => sendToGroup(pgid, Signals.sigstop);
  bool contGroup(int pgid) => sendToGroup(pgid, Signals.sigcont);
  bool termGroup(int pgid) => sendToGroup(pgid, Signals.sigterm);
  bool killGroup(int pgid) => sendToGroup(pgid, Signals.sigkill);
}
