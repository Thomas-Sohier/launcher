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

// Linux input-event ioctl numbers for the 64-bit ABI targeted by the
// application. EVIOCGRAB is _IOW('E', 0x90, int), while EVIOCGKEY(96) is
// _IOR('E', 0x18, 96). Keeping these here makes the exclusive boundary
// explicit instead of relying on a higher-level focus change.
const int _evIoGrab = 0x40044590;
// EVIOCGKEY(96): _IOR('E', 0x18, unsigned char[96]).
// The event type byte ('E') is part of the ioctl number; omitting it makes
// every key-state query fail with ENOTTY on Linux.
const int _evIoCKey = 0x80604518;
const int _evIoCAbsBase = 0x80184540;
const int _keyBitmapBytes = 96;
const int _maxAbsCode = 0x40;

typedef _OpenNative = ffi.Int32 Function(ffi.Pointer<Utf8>, ffi.Int32);
typedef _OpenDart = int Function(ffi.Pointer<Utf8>, int);

typedef _ReadNative = ffi.IntPtr Function(
    ffi.Int32, ffi.Pointer<ffi.Void>, ffi.IntPtr);
typedef _ReadDart = int Function(int, ffi.Pointer<ffi.Void>, int);

typedef _CloseNative = ffi.Int32 Function(ffi.Int32);
typedef _CloseDart = int Function(int);

typedef _IoctlNative = ffi.IntPtr Function(
    ffi.Int32, ffi.Uint64, ffi.Pointer<ffi.Void>);
typedef _IoctlDart = int Function(int, int, ffi.Pointer<ffi.Void>);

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

final class NativeInputAbsInfo extends ffi.Struct {
  @ffi.Int32()
  external int value;
  @ffi.Int32()
  external int minimum;
  @ffi.Int32()
  external int maximum;
  @ffi.Int32()
  external int fuzz;
  @ffi.Int32()
  external int flat;
  @ffi.Int32()
  external int resolution;
}

class EvdevDeviceState {
  const EvdevDeviceState({
    required this.pressedKeys,
    required this.nonNeutralAxes,
  });

  final Set<int> pressedKeys;
  final Set<int> nonNeutralAxes;

  bool get isNeutral => pressedKeys.isEmpty && nonNeutralAxes.isEmpty;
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
  bool _grabbed = false;

  final ffi.Pointer<PollFd> _pollFd;
  final ffi.Pointer<ffi.Uint8> _readBuffer;

  int get fd => _fd;
  bool get isOpen => _fd >= 0;
  bool get isGrabbed => _grabbed;
  bool get supportsGrab => _ffi.hasIoctl;

  /// Whether libc exposes the ioctl entry point required by EVIOCGRAB.
  static bool get supportsExclusiveGrab {
    try {
      return _EvdevFfi.instance.hasIoctl;
    } catch (_) {
      return false;
    }
  }

  /// Exclusively route this evdev node to this process using EVIOCGRAB.
  /// The operation is intentionally explicit: focus alone is not isolation.
  void grab() {
    _setGrab(true);
  }

  void ungrab() {
    if (!isOpen || !_grabbed) return;
    _setGrab(false);
  }

  void _setGrab(bool value) {
    if (!isOpen) throw StateError('Cannot grab a closed evdev device.');
    if (!_ffi.hasIoctl) {
      throw UnsupportedError('libc ioctl is unavailable.');
    }
    final flag = malloc<ffi.Int32>();
    try {
      flag.value = value ? 1 : 0;
      final result = _ffi.ioctl(_fd, _evIoGrab, flag.cast<ffi.Void>());
      if (result < 0) {
        throw FileSystemException(
            'Cannot ${value ? 'grab' : 'release'} evdev device '
            '(errno ${_ffi.errno})',
            path);
      }
      _grabbed = value;
    } finally {
      malloc.free(flag);
    }
  }

  /// Reads the kernel state before/after a hand-off. This is deliberately
  /// queried rather than inferred only from events, because a button may have
  /// been pressed before this process started listening.
  EvdevDeviceState readCurrentState({bool inspectAxes = true}) {
    if (!isOpen) throw StateError('Cannot inspect a closed evdev device.');
    if (!_ffi.hasIoctl) {
      throw UnsupportedError('libc ioctl is unavailable.');
    }

    final keys = malloc<ffi.Uint8>(_keyBitmapBytes);
    try {
      final result = _ffi.ioctl(_fd, _evIoCKey, keys.cast<ffi.Void>());
      if (result < 0) {
        throw FileSystemException(
            'Cannot read evdev key state (errno ${_ffi.errno})', path);
      }
      final pressed = <int>{};
      for (var code = 0; code < _keyBitmapBytes * 8; code++) {
        if ((keys[code >> 3] & (1 << (code & 7))) != 0) pressed.add(code);
      }

      final nonNeutralAxes = <int>{};
      if (!inspectAxes) {
        return EvdevDeviceState(
          pressedKeys: Set.unmodifiable(pressed),
          nonNeutralAxes: const {},
        );
      }
      final absInfo = malloc<NativeInputAbsInfo>();
      try {
        for (var code = 0; code < _maxAbsCode; code++) {
          final request = _evIoCAbsBase + (code << 8);
          if (_ffi.ioctl(_fd, request, absInfo.cast<ffi.Void>()) < 0) {
            continue; // ENOTTY: this device does not expose this axis.
          }
          final value = absInfo.ref.value;
          final min = absInfo.ref.minimum;
          final max = absInfo.ref.maximum;
          final center = (min + max) / 2;
          final tolerance =
              min < 0 && max > 0 ? ((max - min) / 20).clamp(1, 4096) : 0;
          final neutral = min < 0 && max > 0
              ? (value - center).abs() <= tolerance
              : value == min;
          if (!neutral) nonNeutralAxes.add(code);
        }
      } finally {
        malloc.free(absInfo);
      }
      return EvdevDeviceState(
        pressedKeys: Set.unmodifiable(pressed),
        nonNeutralAxes: Set.unmodifiable(nonNeutralAxes),
      );
    } finally {
      malloc.free(keys);
    }
  }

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
      if (_grabbed) {
        try {
          ungrab();
        } catch (_) {
          // Closing the descriptor still releases a kernel grab.
          _grabbed = false;
        }
      }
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
    this.ioctl,
    this.poll,
    this._errnoLocation,
  );

  final _OpenDart open;
  final _ReadDart read;
  final _CloseDart close;
  final _IoctlDart ioctl;
  final _PollDart poll;
  bool get hasIoctl => true;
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
      libc.lookupFunction<_IoctlNative, _IoctlDart>('ioctl'),
      libc.lookupFunction<_PollNative, _PollDart>('poll'),
      errnoFunc,
    );
  }
}
