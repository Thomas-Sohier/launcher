// Layer 1 — evdev FFI (Annexe B, `evdev_ffi.dart`).

import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:launcher_input/launcher_input.dart';

const int kInputEventSize = 24;
const int _kEventsBatchCount = 64;
const int _kReadBufferSize = kInputEventSize * _kEventsBatchCount;

const int _oRdonly = 0x0000;
const int _oNonblock = 0x0800;
const int pollin = 0x0001;

typedef _OpenNative = ffi.Int32 Function(ffi.Pointer<Utf8>, ffi.Int32);
typedef _OpenDart = int Function(ffi.Pointer<Utf8>, int);

typedef _ReadNative = ffi.IntPtr Function(
    ffi.Int32, ffi.Pointer<ffi.Void>, ffi.IntPtr);
typedef _ReadDart = int Function(int, ffi.Pointer<ffi.Void>, int);

typedef _CloseNative = ffi.Int32 Function(ffi.Int32);
typedef _CloseDart = int Function(int);

typedef _PollNative = ffi.Int32 Function(
    ffi.Pointer<PollFd>, ffi.Uint64, ffi.Int32);
typedef _PollDart = int Function(ffi.Pointer<PollFd>, int, int);

typedef _ErrnoLocationNative = ffi.Pointer<ffi.Int32> Function();
typedef _ErrnoLocationDart = ffi.Pointer<ffi.Int32> Function();

final class PollFd extends ffi.Struct {
  @ffi.Int32()
  external int fd;
  @ffi.Int16()
  external int events;
  @ffi.Int16()
  external int revents;
}

final class NativeInputEvent extends ffi.Struct {
  @ffi.Int64()
  external int tvSec;
  @ffi.Int64()
  external int tvUsec;

  @ffi.Uint16()
  external int type;

  @ffi.Uint16()
  external int code;

  @ffi.Int32()
  external int value;
}

class EvdevDevice {
  EvdevDevice._(this._ffi, this.path, this._fd)
      : _pollFd = malloc<PollFd>(),
        _readBuffer = malloc<ffi.Uint8>(_kReadBufferSize) {
    _pollFd.ref
      ..fd = _fd
      ..events = pollin
      ..revents = 0;
  }

  final _EvdevFfi _ffi;
  final String path;
  int _fd;

  final ffi.Pointer<PollFd> _pollFd;
  final ffi.Pointer<ffi.Uint8> _readBuffer;

  int get fd => _fd;
  bool get isOpen => _fd >= 0;

  /// Helper statique pour exécuter un poll() multiplexé depuis l'Isolate.
  static int _poll(ffi.Pointer<PollFd> fds, int count, int timeoutMs) {
    return _EvdevFfi.instance.poll(fds, count, timeoutMs);
  }

  static EvdevDevice open(String path) {
    final lib = _EvdevFfi.instance;
    final cPath = path.toNativeUtf8();
    try {
      final fd = lib.open(cPath, _oRdonly | _oNonblock);
      if (fd < 0) {
        final err = lib.errno;
        final reason = switch (err) {
          13 => 'Permission denied (EACCES). Is user in the "input" group?',
          2 => 'Device node not found (ENOENT).',
          _ => 'POSIX errno: $err',
        };
        throw FileSystemException('Cannot open evdev node ($reason)', path);
      }
      return EvdevDevice._(lib, path, fd);
    } finally {
      malloc.free(cPath);
    }
  }

  List<InputEvent> readAvailable(Duration timeout) {
    if (!isOpen) return const [];

    _pollFd.ref.revents = 0;
    final ready = _ffi.poll(_pollFd, 1, timeout.inMilliseconds);
    if (ready <= 0) return const [];
    if ((_pollFd.ref.revents & pollin) == 0) return const [];

    return drainAvailable();
  }

  List<InputEvent> drainAvailable() {
    if (!isOpen) return const [];

    final events = <InputEvent>[];
    final nativeEvents = _readBuffer.cast<NativeInputEvent>();

    while (true) {
      final bytesRead =
          _ffi.read(_fd, _readBuffer.cast<ffi.Void>(), _kReadBufferSize);
      if (bytesRead <= 0) break;

      final count = bytesRead ~/ kInputEventSize;
      for (var i = 0; i < count; i++) {
        final ev = nativeEvents[i];
        events.add(InputEvent(ev.type, ev.code, ev.value));
      }

      if (bytesRead < _kReadBufferSize) break;
    }

    return events;
  }

  void close() {
    if (_fd >= 0) {
      _ffi.close(_fd);
      _fd = -1;
      malloc.free(_pollFd);
      malloc.free(_readBuffer);
    }
  }
}

/// Owns the reusable poll buffer. No native pointers cross this API boundary.
/// Call only from a worker isolate: waiting here blocks the current isolate.
class EvdevPoller {
  ffi.Pointer<PollFd>? _buffer;
  int _capacity = 0;
  bool _disposed = false;

  List<EvdevDevice> wait(List<EvdevDevice> devices,
      {required Duration timeout}) {
    if (_disposed) throw StateError('EvdevPoller is disposed.');
    if (timeout.isNegative) throw ArgumentError.value(timeout, 'timeout');
    if (devices.isEmpty) return const [];
    if (devices.any((device) => !device.isOpen)) {
      throw StateError('Cannot poll a closed device.');
    }
    if (devices.length > _capacity) {
      final next = malloc<PollFd>(devices.length + 4);
      if (_buffer != null) malloc.free(_buffer!);
      _buffer = next;
      _capacity = devices.length + 4;
    }
    final buffer = _buffer!;
    for (var i = 0; i < devices.length; i++) {
      buffer[i]
        ..fd = devices[i].fd
        ..events = pollin
        ..revents = 0;
    }
    final count =
        EvdevDevice._poll(buffer, devices.length, timeout.inMilliseconds);
    if (count <= 0) return const [];
    return [
      for (var i = 0; i < devices.length; i++)
        if ((buffer[i].revents & pollin) != 0) devices[i],
    ];
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_buffer != null) malloc.free(_buffer!);
    _buffer = null;
    _capacity = 0;
  }
}

ffi.DynamicLibrary _openLibc() {
  const candidates = ['libc.so.6', 'libc.so'];
  for (final name in candidates) {
    try {
      return ffi.DynamicLibrary.open(name);
    } catch (_) {}
  }
  return ffi.DynamicLibrary.process();
}

class _EvdevFfi {
  _EvdevFfi._(
    this.open,
    this.read,
    this.close,
    this.poll,
    this._errnoLocation,
  );

  final _OpenDart open;
  final _ReadDart read;
  final _CloseDart close;
  final _PollDart poll;
  final _ErrnoLocationDart? _errnoLocation;

  int get errno => _errnoLocation?.call().value ?? -1;

  static _EvdevFfi? _cached;
  static _EvdevFfi get instance {
    final c = _cached;
    if (c != null) return c;
    if (!Platform.isLinux) {
      throw UnsupportedError('evdev input is only supported on Linux.');
    }
    if (ffi.sizeOf<ffi.IntPtr>() != 8) {
      throw UnsupportedError(
          'The evdev input_event ABI requires 64-bit Linux.');
    }

    final libc = _openLibc();

    _ErrnoLocationDart? errnoFunc;
    try {
      errnoFunc = libc.lookupFunction<_ErrnoLocationNative, _ErrnoLocationDart>(
          '__errno_location');
    } catch (_) {
      try {
        errnoFunc =
            libc.lookupFunction<_ErrnoLocationNative, _ErrnoLocationDart>(
                '__errno');
      } catch (_) {}
    }

    return _cached = _EvdevFfi._(
      libc.lookupFunction<_OpenNative, _OpenDart>('open'),
      libc.lookupFunction<_ReadNative, _ReadDart>('read'),
      libc.lookupFunction<_CloseNative, _CloseDart>('close'),
      libc.lookupFunction<_PollNative, _PollDart>('poll'),
      errnoFunc,
    );
  }
}
