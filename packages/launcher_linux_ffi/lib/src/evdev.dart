// Layer 1 — evdev FFI (Annexe B, `evdev_ffi.dart`).

import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_linux_ffi/src/libc.dart';

const int kInputEventSize = 24;
const int _kEventsBatchCount = 64;
const int _kReadBufferSize = kInputEventSize * _kEventsBatchCount;

const int _oRdonly = 0x0000;
const int _oNonblock = 0x0800;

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
// EVIOCSMASK: _IOW('E', 0x93, struct input_mask), 16 bytes.
const int _evIoCSMask = 0x40104593;
const int _evSyn = 0x00;
const int _evKey = 0x01;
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

typedef _ErrnoLocationNative = ffi.Pointer<ffi.Int32> Function();
typedef _ErrnoLocationDart = ffi.Pointer<ffi.Int32> Function();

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

/// `struct input_mask` (linux/input.h).
final class _NativeInputMask extends ffi.Struct {
  @ffi.Uint32()
  external int type;
  @ffi.Uint32()
  external int codesSize;
  @ffi.Uint64()
  external int codes;
}

/// What a refused `open` of an event node means, from its errno.
InputDeviceFailure evdevFailureOf(int? errno) => switch (errno) {
      1 || 13 => InputDeviceFailure.permissionDenied, // EPERM, EACCES
      2 || 6 || 19 => InputDeviceFailure.vanished, // ENOENT, ENXIO, ENODEV
      _ => InputDeviceFailure.other,
    };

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
      : _readBuffer = malloc<ffi.Uint8>(_kReadBufferSize);

  final _EvdevFfi _ffi;
  final String path;
  int _fd;
  bool _grabbed = false;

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

  /// Asks the kernel to deliver only the keys [codes] to this reader (Linux
  /// 4.4): sticks, motion sensors and other keys no longer wake it up. Other
  /// readers of the device are not affected. False when refused; every event
  /// then keeps coming.
  bool listenOnlyToKeys(Iterable<int> codes) {
    if (!isOpen) throw StateError('Cannot filter a closed evdev device.');
    // Under EV_SYN the mask selects event types, not codes.
    return _setMask(_evKey, codes, _keyBitmapBytes) &&
        _setMask(_evSyn, const [_evKey], 4);
  }

  bool _setMask(int type, Iterable<int> codes, int bytes) => using((arena) {
        final bitmap = arena<ffi.Uint8>(bytes);
        bitmap.asTypedList(bytes).fillRange(0, bytes, 0);
        for (final code in codes) {
          RangeError.checkValueInInterval(code, 0, bytes * 8 - 1, 'code');
          bitmap[code >> 3] |= 1 << (code & 7);
        }
        final mask = arena<_NativeInputMask>();
        mask.ref
          ..type = type
          ..codesSize = bytes
          ..codes = bitmap.address;
        return _ffi.ioctl(_fd, _evIoCSMask, mask.cast()) >= 0;
      });

  /// Default signed 16-bit axis range used when `EVIOCGABS` fails or reports
  /// an empty range.
  static const ({int min, int max}) defaultAxisRange = (
    min: -32768,
    max: 32767,
  );

  /// Computes the Linux `EVIOCGABS(code)` ioctl request number:
  /// `_IOR('E', 0x40 + code, struct input_absinfo)`.
  static int absInfoIoctl(int code) {
    RangeError.checkValueInInterval(code, 0, _maxAbsCode - 1, 'code');
    return _evIoCAbsBase + code;
  }

  /// Reads the hardware `(min, max)` bounds for [axis] via `EVIOCGABS(axis)`.
  /// Falls back to [defaultAxisRange] if the device is closed, `ioctl` is
  /// unavailable or fails, or the kernel reports `min >= max`.
  ({int min, int max}) readAbsRange(int axis) {
    if (!isOpen || !_ffi.hasIoctl || axis < 0 || axis >= _maxAbsCode) {
      return defaultAxisRange;
    }
    final absInfo = malloc<NativeInputAbsInfo>();
    try {
      final result =
          _ffi.ioctl(_fd, absInfoIoctl(axis), absInfo.cast<ffi.Void>());
      if (result < 0) return defaultAxisRange;
      final min = absInfo.ref.minimum;
      final max = absInfo.ref.maximum;
      if (min >= max) return defaultAxisRange;
      return (min: min, max: max);
    } finally {
      malloc.free(absInfo);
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
          final request = absInfoIoctl(code);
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

  static EvdevDevice open(String path) {
    final lib = _EvdevFfi.instance;
    final cPath = path.toNativeUtf8();
    try {
      final fd = lib.open(cPath, _oRdonly | _oNonblock);
      if (fd < 0) {
        final err = lib.errno;
        throw FileSystemException(
          'Cannot open evdev node',
          path,
          OSError('', err),
        );
      }
      return EvdevDevice._(lib, path, fd);
    } finally {
      malloc.free(cPath);
    }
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
      malloc.free(_readBuffer);
    }
  }
}

class _EvdevFfi {
  _EvdevFfi._(
    this.open,
    this.read,
    this.close,
    this.ioctl,
    this._errnoLocation,
  );

  final _OpenDart open;
  final _ReadDart read;
  final _CloseDart close;
  final _IoctlDart ioctl;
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

    final libc = openLibc();

    _ErrnoLocationDart? errnoFunc;
    try {
      errnoFunc = libc.lookupFunction<_ErrnoLocationNative, _ErrnoLocationDart>(
          '__errno_location');
    } on ArgumentError {
      try {
        errnoFunc =
            libc.lookupFunction<_ErrnoLocationNative, _ErrnoLocationDart>(
                '__errno');
      } on ArgumentError {
        // Neither symbol: errno stays unknown.
      }
    }

    return _cached = _EvdevFfi._(
      libc.lookupFunction<_OpenNative, _OpenDart>('open'),
      libc.lookupFunction<_ReadNative, _ReadDart>('read'),
      libc.lookupFunction<_CloseNative, _CloseDart>('close'),
      libc.lookupFunction<_IoctlNative, _IoctlDart>('ioctl'),
      errnoFunc,
    );
  }
}
