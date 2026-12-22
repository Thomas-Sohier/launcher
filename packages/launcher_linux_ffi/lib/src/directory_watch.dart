// Layer 0 — inotify: a directory's entries appearing, leaving or changing
// permissions, as a descriptor for [FdPoller].
//
// `Directory.watch` delivers through the isolate's event loop, which a worker
// asleep in poll() does not run.

import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:launcher_linux_ffi/src/fd_wait.dart';
import 'package:launcher_linux_ffi/src/libc.dart';

const int _inNonblock = 0x800;
const int _inCloexec = 0x80000;
const int _inAttrib = 0x4;
const int _inMovedFrom = 0x40;
const int _inMovedTo = 0x80;
const int _inCreate = 0x100;
const int _inDelete = 0x200;
const int _mask = _inAttrib | _inMovedFrom | _inMovedTo | _inCreate | _inDelete;
const int _bufferSize = 4096;

/// Owns an inotify descriptor; close it after use.
class DirectoryWatch {
  DirectoryWatch() : _fd = _InotifyFfi.instance.open();

  int _fd;

  /// Readable when a watched directory changed.
  int get fd => _fd;

  /// Watches [path] too. False when it does not exist or cannot be read;
  /// adding a directory twice is harmless.
  bool add(String path) => using((arena) {
        if (_fd < 0) throw StateError('DirectoryWatch is closed.');
        final native = path.toNativeUtf8(allocator: arena);
        return _InotifyFfi.instance.addWatch(_fd, native, _mask) >= 0;
      });

  /// Forgets the changes received so far, without blocking.
  void drain() => using((arena) {
        if (_fd < 0) throw StateError('DirectoryWatch is closed.');
        final buffer = arena<ffi.Uint8>(_bufferSize);
        while (
            _InotifyFfi.instance.read(_fd, buffer.cast(), _bufferSize) > 0) {}
      });

  void close() {
    if (_fd < 0) return;
    _InotifyFfi.instance.close(_fd);
    _fd = -1;
  }
}

class _InotifyFfi {
  _InotifyFfi(ffi.DynamicLibrary libc)
      : _init = libc.lookupFunction<ffi.Int32 Function(ffi.Int32),
            int Function(int)>('inotify_init1', isLeaf: true),
        addWatch = libc.lookupFunction<
                ffi.Int32 Function(ffi.Int32, ffi.Pointer<Utf8>, ffi.Uint32),
                int Function(int, ffi.Pointer<Utf8>, int)>('inotify_add_watch',
            isLeaf: true),
        read = libc.lookupFunction<
            ffi.IntPtr Function(ffi.Int32, ffi.Pointer<ffi.Void>, ffi.Size),
            int Function(
                int, ffi.Pointer<ffi.Void>, int)>('read', isLeaf: true),
        close = libc.lookupFunction<ffi.Int32 Function(ffi.Int32),
            int Function(int)>('close', isLeaf: true);

  final int Function(int) _init;
  final int Function(int, ffi.Pointer<Utf8>, int) addWatch;
  final int Function(int, ffi.Pointer<ffi.Void>, int) read;
  final int Function(int) close;

  int open() {
    final fd = _init(_inNonblock | _inCloexec);
    if (fd < 0) throw const FdException('Cannot create an inotify instance');
    return fd;
  }

  static _InotifyFfi? _cached;
  static _InotifyFfi get instance {
    final cached = _cached;
    if (cached != null) return cached;
    if (!Platform.isLinux) {
      throw UnsupportedError('inotify is only supported on Linux.');
    }
    return _cached = _InotifyFfi(openLibc());
  }
}
