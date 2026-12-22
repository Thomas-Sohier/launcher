// Layer 0 — end of a process this one did not start, through a pidfd: its
// descriptor becomes readable when the process exits (Linux 5.3, glibc 2.36).

import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';

import 'package:launcher_linux_ffi/src/fd_wait.dart';
import 'package:launcher_linux_ffi/src/libc.dart';

/// Waits for processes to exit, each on a worker isolate asleep in poll().
class ProcessExits {
  final Map<WakeSignal, Future<void>> _waits = {};
  bool _disposed = false;

  /// Completes with true once [pid] has exited (at once if it does not exist
  /// any more), with false when that cannot be known here — old kernel or C
  /// library, sandbox — or after [dispose]. Never fails.
  Future<bool> of(int pid) async {
    if (_disposed) return false;
    final int fd;
    switch (_PidfdFfi.instance?.open(pid)) {
      case null:
        return false;
      case < 0:
        return !Directory('/proc/$pid').existsSync();
      case final opened:
        fd = opened;
    }
    final WakeSignal wake;
    try {
      wake = WakeSignal();
    } on FdException {
      _PidfdFfi.instance!.close(fd);
      return false;
    }
    final waiting = _waitReadable(fd, wake.fd);
    _waits[wake] = waiting.then((_) {}, onError: (Object _) {});
    try {
      return await waiting;
    } catch (_) {
      return false;
    } finally {
      unawaited(_waits.remove(wake));
      _PidfdFfi.instance!.close(fd);
      wake.close();
    }
  }

  /// Ends the waits in progress, and their isolates.
  Future<void> dispose() async {
    _disposed = true;
    final pending = _waits.values.toList();
    for (final wake in _waits.keys) {
      wake.signal();
    }
    await Future.wait(pending);
  }
}

/// True when [fd] became readable, false when [wakeFd] was signalled first.
Future<bool> _waitReadable(int fd, int wakeFd) => Isolate.run(() {
      final poller = FdPoller();
      try {
        while (true) {
          final ready = poller.wait([fd, wakeFd]).readable;
          if (ready.contains(fd)) return true;
          if (ready.contains(wakeFd)) return false;
        }
      } finally {
        poller.dispose();
      }
    }, debugName: 'process-exit');

class _PidfdFfi {
  _PidfdFfi(ffi.DynamicLibrary libc)
      : _open = libc.lookupFunction<ffi.Int32 Function(ffi.Int32, ffi.Uint32),
            int Function(int, int)>('pidfd_open', isLeaf: true),
        close = libc.lookupFunction<ffi.Int32 Function(ffi.Int32),
            int Function(int)>('close', isLeaf: true);

  final int Function(int, int) _open;
  final int Function(int) close;

  int open(int pid) => _open(pid, 0);

  /// Null off Linux or with a C library that lacks pidfd_open.
  static final _PidfdFfi? instance = _load();

  static _PidfdFfi? _load() {
    if (!Platform.isLinux) return null;
    try {
      return _PidfdFfi(openLibc());
    } on ArgumentError {
      return null;
    }
  }
}
