// Layer 0 — POSIX signal primitives via dart:ffi.

import 'dart:ffi' as ffi;
import 'dart:io';

class Signals {
  static const int sigkill = 9;
  static const int sigterm = 15;
  static const int sigcont = 18;
  static const int sigstop = 19;

  const Signals._();
}

const int _ePerm = 1;
const int _eSrch = 3;

typedef _KillNative = ffi.Int32 Function(ffi.Int32 pid, ffi.Int32 sig);
typedef _KillDart = int Function(int pid, int sig);

typedef _KillpgNative = ffi.Int32 Function(ffi.Int32 pgrp, ffi.Int32 sig);
typedef _KillpgDart = int Function(int pgrp, int sig);

typedef _ErrnoLocationNative = ffi.Pointer<ffi.Int32> Function();
typedef _ErrnoLocationDart = ffi.Pointer<ffi.Int32> Function();

ffi.DynamicLibrary _openLibc() {
  const candidates = ['libc.so.6', 'libc.so'];
  for (final name in candidates) {
    try {
      return ffi.DynamicLibrary.open(name);
    } catch (_) {}
  }
  return ffi.DynamicLibrary.process();
}

class PosixSignals {
  PosixSignals._(
    this._kill,
    this._killpg,
    this._errnoLocation,
  );

  final _KillDart _kill;
  final _KillpgDart _killpg;
  final _ErrnoLocationDart? _errnoLocation;

  static PosixSignals? _instance;
  static PosixSignals get instance => PosixSignals();

  int get lastErrno => _errnoLocation?.call().value ?? 0;

  factory PosixSignals() {
    final existing = _instance;
    if (existing != null) return existing;

    if (!Platform.isLinux) {
      throw UnsupportedError('PosixSignals is only supported on Linux.');
    }

    final libc = _openLibc();

    final kill = libc.lookupFunction<_KillNative, _KillDart>(
      'kill',
      isLeaf: true,
    );
    final killpg = libc.lookupFunction<_KillpgNative, _KillpgDart>(
      'killpg',
      isLeaf: true,
    );

    _ErrnoLocationDart? errnoFunc;
    try {
      errnoFunc = libc.lookupFunction<_ErrnoLocationNative, _ErrnoLocationDart>(
        '__errno_location',
        isLeaf: true,
      );
    } catch (_) {
      try {
        errnoFunc = libc.lookupFunction<_ErrnoLocationNative, _ErrnoLocationDart>(
          '__errno',
          isLeaf: true,
        );
      } catch (_) {}
    }

    return _instance = PosixSignals._(kill, killpg, errnoFunc);
  }

  bool sendToPid(int pid, int sig) => _kill(pid, sig) == 0;

  bool sendToGroup(int pgid, int sig) {
    if (pgid <= 1) {
      throw ArgumentError.value(
        pgid,
        'pgid',
        'Refusing to send signal to system or self process group.',
      );
    }

    final r = _kill(-pgid, sig);
    if (r == 0) return true;

    return _killpg(pgid, sig) == 0;
  }

  bool groupAlive(int pgid) {
    if (pgid <= 1) return false;

    final res = _kill(-pgid, 0);
    if (res == 0) return true;

    return lastErrno == _ePerm;
  }

  bool pidAlive(int pid) {
    if (pid <= 1) return false;
    final res = _kill(pid, 0);
    if (res == 0) return true;
    return lastErrno == _ePerm;
  }

  bool stopGroup(int pgid) => sendToGroup(pgid, Signals.sigstop);
  bool contGroup(int pgid) => sendToGroup(pgid, Signals.sigcont);
  bool termGroup(int pgid) => sendToGroup(pgid, Signals.sigterm);
  bool killGroup(int pgid) => sendToGroup(pgid, Signals.sigkill);
}
