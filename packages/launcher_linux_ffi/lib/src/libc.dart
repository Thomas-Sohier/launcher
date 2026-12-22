import 'dart:ffi' as ffi;

/// The process's C library.
ffi.DynamicLibrary openLibc() {
  const candidates = ['libc.so.6', 'libc.so'];
  for (final name in candidates) {
    try {
      return ffi.DynamicLibrary.open(name);
    } on ArgumentError {
      // Not under this name: try the next one.
    }
  }
  return ffi.DynamicLibrary.process();
}
