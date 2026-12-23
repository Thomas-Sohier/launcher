// Layer 0 — sleeping until something happens.
//
// A worker isolate has nothing to do between two events: it must not wake up
// to check. [FdPoller] sleeps in poll() on every descriptor the worker cares
// about, without timeout; [WakeSignal] (an eventfd) is the one the owner of
// the worker signals to hand it a command or stop it.

import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:launcher_linux_ffi/src/libc.dart';

const int _pollin = 0x1;
const int _pollerr = 0x8;
const int _pollhup = 0x10;
const int _pollnval = 0x20;
const int _efdNonblock = 0x800;
const int _efdCloexec = 0x80000;
const int _eBadf = 9;
const int _eFault = 14;
const int _eInval = 22;

/// A native wait that cannot work, as opposed to one that found nothing.
class FdException implements Exception {
  const FdException(this.message, {this.errno});

  final String message;
  final int? errno;

  @override
  String toString() =>
      'FdException: $message${errno == null ? '' : ' (errno $errno)'}';
}

/// What a wait ended on; empty after a timeout.
class FdReadiness {
  const FdReadiness(this.readable, this.failed);

  static const none = FdReadiness({}, {});

  final Set<int> readable;

  /// Hung up or in error (a device unplugged): poll() reports these at once,
  /// every time, until they are closed.
  final Set<int> failed;
}

/// poll() over a set of descriptors that may change at each call. Owns its
/// buffer; [wait] blocks the isolate, call it from a worker.
class FdPoller {
  ffi.Pointer<_PollFd>? _buffer;
  int _capacity = 0;
  bool _disposed = false;

  /// Sleeps until one of [fds] is ready, or [timeout] when there is one. May
  /// return early with nothing ready (a signal): callers loop.
  FdReadiness wait(List<int> fds, {Duration? timeout}) {
    if (_disposed) throw StateError('FdPoller is disposed.');
    if (timeout != null && timeout.isNegative) {
      throw ArgumentError.value(timeout, 'timeout');
    }
    if (fds.isEmpty) {
      throw ArgumentError.value(fds, 'fds', 'Nothing to wait for');
    }
    final buffer = _reserve(fds.length);
    for (var i = 0; i < fds.length; i++) {
      buffer[i]
        ..fd = fds[i]
        ..events = _pollin
        ..revents = 0;
    }
    final libc = _WaitFfi.instance;
    final ready = libc.poll(buffer, fds.length, _milliseconds(timeout));
    if (ready < 0) {
      // Anything else is an interruption: nothing is ready yet.
      final errno = libc.errno;
      if (errno == _eBadf || errno == _eFault || errno == _eInval) {
        throw FdException('Cannot wait for descriptors', errno: errno);
      }
      return FdReadiness.none;
    }
    if (ready == 0) return FdReadiness.none;
    final readable = <int>{};
    final failed = <int>{};
    for (var i = 0; i < fds.length; i++) {
      final revents = buffer[i].revents;
      if (revents & _pollin != 0) readable.add(fds[i]);
      if (revents & (_pollerr | _pollhup | _pollnval) != 0) failed.add(fds[i]);
    }
    return FdReadiness(readable, failed);
  }

  /// Rounded up: waking before the delay would wait again for nothing.
  static int _milliseconds(Duration? timeout) =>
      timeout == null ? -1 : (timeout.inMicroseconds + 999) ~/ 1000;

  ffi.Pointer<_PollFd> _reserve(int count) {
    final current = _buffer;
    if (current != null && count <= _capacity) return current;
    if (current != null) malloc.free(current);
    _capacity = count + 4;
    return _buffer = malloc<_PollFd>(_capacity);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_buffer case final buffer?) malloc.free(buffer);
    _buffer = null;
  }
}

/// Wakes a worker isolate asleep in [FdPoller.wait].
///
/// The owner creates it, passes [fd] to the worker, and closes it once the
/// worker is gone — never before: the number could be given to another file
/// under a running poll().
class WakeSignal {
  WakeSignal() : fd = _WaitFfi.instance.newEventFd();

  /// The worker's side: same descriptor, which the owner closes.
  const WakeSignal.attach(this.fd);

  final int fd;

  void signal() => _WaitFfi.instance.addToEventFd(fd);

  /// Forgets the signals received so far.
  void clear() => drain();

  /// Returns and resets the number of signals received so far (0 if none).
  int drain() => _WaitFfi.instance.drainEventFd(fd);

  void close() => _WaitFfi.instance.close(fd);
}

final class _PollFd extends ffi.Struct {
  @ffi.Int32()
  external int fd;
  @ffi.Int16()
  external int events;
  @ffi.Int16()
  external int revents;
}

typedef _PollNative = ffi.Int32 Function(
    ffi.Pointer<_PollFd>, ffi.UnsignedLong, ffi.Int32);
typedef _PollDart = int Function(ffi.Pointer<_PollFd>, int, int);
typedef _EventfdNative = ffi.Int32 Function(ffi.Uint32, ffi.Int32);
typedef _EventfdDart = int Function(int, int);
typedef _TransferNative = ffi.IntPtr Function(
    ffi.Int32, ffi.Pointer<ffi.Void>, ffi.Size);
typedef _TransferDart = int Function(int, ffi.Pointer<ffi.Void>, int);
typedef _CloseNative = ffi.Int32 Function(ffi.Int32);
typedef _CloseDart = int Function(int);
typedef _ErrnoNative = ffi.Pointer<ffi.Int32> Function();
typedef _ErrnoDart = ffi.Pointer<ffi.Int32> Function();

class _WaitFfi {
  _WaitFfi(ffi.DynamicLibrary libc)
      // poll() blocks and must not be a leaf call.
      : poll = libc.lookupFunction<_PollNative, _PollDart>('poll'),
        _eventfd = libc.lookupFunction<_EventfdNative, _EventfdDart>('eventfd',
            isLeaf: true),
        _read = libc.lookupFunction<_TransferNative, _TransferDart>('read',
            isLeaf: true),
        _write = libc.lookupFunction<_TransferNative, _TransferDart>('write',
            isLeaf: true),
        close = libc.lookupFunction<_CloseNative, _CloseDart>('close',
            isLeaf: true),
        _errnoLocation = libc.lookupFunction<_ErrnoNative, _ErrnoDart>(
            '__errno_location',
            isLeaf: true);

  final _PollDart poll;
  final _EventfdDart _eventfd;
  final _TransferDart _read;
  final _TransferDart _write;
  final _CloseDart close;
  final _ErrnoDart _errnoLocation;

  int get errno => _errnoLocation().value;

  int newEventFd() {
    final fd = _eventfd(0, _efdNonblock | _efdCloexec);
    if (fd < 0) {
      throw FdException('Cannot create the wake-up eventfd', errno: errno);
    }
    return fd;
  }

  void addToEventFd(int fd) => using((arena) {
        final one = arena<ffi.Uint64>()..value = 1;
        _write(fd, one.cast(), ffi.sizeOf<ffi.Uint64>());
      });

  int drainEventFd(int fd) => using((arena) {
        final value = arena<ffi.Uint64>();
        final read = _read(fd, value.cast(), ffi.sizeOf<ffi.Uint64>());
        return read == ffi.sizeOf<ffi.Uint64>() ? value.value : 0;
      });

  static _WaitFfi? _cached;
  static _WaitFfi get instance {
    final cached = _cached;
    if (cached != null) return cached;
    if (!Platform.isLinux) {
      throw UnsupportedError('Waiting on descriptors requires Linux.');
    }
    return _cached = _WaitFfi(openLibc());
  }
}
