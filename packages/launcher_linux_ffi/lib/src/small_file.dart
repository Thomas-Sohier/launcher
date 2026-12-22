// Layer 0 — whole small files (/proc, /sys) in three system calls.
//
// `File.readAsBytesSync` costs several times the read itself, which shows when
// a scan of /proc opens a file per process on the thread that draws.

import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:launcher_linux_ffi/src/libc.dart';

const int _oCloexec = 0x80000;
const int _chunk = 4096;

/// The content of [path], or null when it cannot be opened or read (a process
/// that just ended). Linux only.
Uint8List? readSmallFile(String path) => using((arena) {
      final libc = _FileFfi.instance;
      final fd = libc.open(path.toNativeUtf8(allocator: arena), _oCloexec);
      if (fd < 0) return null;
      try {
        final buffer = arena<ffi.Uint8>(_chunk);
        final content = BytesBuilder();
        while (true) {
          final count = libc.read(fd, buffer.cast(), _chunk);
          if (count < 0) return null;
          if (count == 0) return content.takeBytes();
          content.add(buffer.asTypedList(count));
        }
      } finally {
        libc.close(fd);
      }
    });

class _FileFfi {
  _FileFfi(ffi.DynamicLibrary libc)
      : open = libc.lookupFunction<
            ffi.Int32 Function(ffi.Pointer<Utf8>, ffi.Int32),
            int Function(ffi.Pointer<Utf8>, int)>('open', isLeaf: true),
        read = libc.lookupFunction<
            ffi.IntPtr Function(ffi.Int32, ffi.Pointer<ffi.Void>, ffi.Size),
            int Function(
                int, ffi.Pointer<ffi.Void>, int)>('read', isLeaf: true),
        close = libc.lookupFunction<ffi.Int32 Function(ffi.Int32),
            int Function(int)>('close', isLeaf: true);

  final int Function(ffi.Pointer<Utf8>, int) open;
  final int Function(int, ffi.Pointer<ffi.Void>, int) read;
  final int Function(int) close;

  static _FileFfi? _cached;
  static _FileFfi get instance {
    final cached = _cached;
    if (cached != null) return cached;
    if (!Platform.isLinux) {
      throw UnsupportedError('readSmallFile is only supported on Linux.');
    }
    return _cached = _FileFfi(openLibc());
  }
}
