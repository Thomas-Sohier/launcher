// Layer 1 — evdev FFI (Annexe B, `evdev_ffi.dart`).
//
// Focus-independent input at the kernel evdev level: we open /dev/input/event*
// directly, poll() for readiness and read() fixed-size `struct input_event`
// records. This is what lets the launcher see the Guide button even while a
// fullscreen application (RetroArch, Moonlight) is in the foreground — no
// Wayland focus stealing, no EVIOCGRAB (§7 "écoute passive").
//
// Only the read path is bound here (open/read/close/poll). Discovery,
// binding detection and the learning mode live in the layers above.

import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Size of `struct input_event` on Linux/x86-64:
/// struct timeval (2×long = 16) + type(u16) + code(u16) + value(s32) = 24.
const int kInputEventSize = 24;

// open flags
const int _oRdonly = 0x0000;
const int _oNonblock = 0x0800;

// poll events
const int pollin = 0x0001;

// evdev event types (linux/input-event-codes.h)
const int evSyn = 0x00;
const int evKey = 0x01;
const int evAbs = 0x03;

// int open(const char *pathname, int flags);
typedef _OpenNative = ffi.Int32 Function(ffi.Pointer<Utf8>, ffi.Int32);
typedef _OpenDart = int Function(ffi.Pointer<Utf8>, int);

// ssize_t read(int fd, void *buf, size_t count);
typedef _ReadNative = ffi.IntPtr Function(
    ffi.Int32, ffi.Pointer<ffi.Uint8>, ffi.IntPtr);
typedef _ReadDart = int Function(int, ffi.Pointer<ffi.Uint8>, int);

// int close(int fd);
typedef _CloseNative = ffi.Int32 Function(ffi.Int32);
typedef _CloseDart = int Function(int);

// int poll(struct pollfd *fds, nfds_t nfds, int timeout);
typedef _PollNative = ffi.Int32 Function(
    ffi.Pointer<_PollFd>, ffi.Uint64, ffi.Int32);
typedef _PollDart = int Function(ffi.Pointer<_PollFd>, int, int);

/// struct pollfd { int fd; short events; short revents; }
final class _PollFd extends ffi.Struct {
  @ffi.Int32()
  external int fd;
  @ffi.Int16()
  external int events;
  @ffi.Int16()
  external int revents;
}

/// A single decoded kernel input event.
class InputEvent {
  const InputEvent(this.type, this.code, this.value);

  final int type;
  final int code;
  final int value;

  bool get isSyn => type == evSyn;
  bool get isKey => type == evKey;

  /// For EV_KEY: value 1 = press, 0 = release, 2 = autorepeat.
  bool get isPress => type == evKey && value == 1;
  bool get isRelease => type == evKey && value == 0;

  @override
  String toString() => 'InputEvent(type:$type code:0x${code.toRadixString(16)} '
      'value:$value)';
}

/// Low-level, blocking-with-timeout reader for one evdev device node.
///
/// This class holds an OS file descriptor; call [close] when done. It is
/// intended to be driven from a dedicated isolate (see [input_isolate.dart]).
class EvdevDevice {
  EvdevDevice._(this._ffi, this.path, this._fd);

  final _EvdevFfi _ffi;
  final String path;
  int _fd;

  bool get isOpen => _fd >= 0;

  /// Opens [path] in non-blocking mode. Throws [FileSystemException] if the
  /// node cannot be opened (missing device, or permission — see §11: the
  /// user must be in the `input` group or covered by a udev rule).
  static EvdevDevice open(String path) {
    final lib = _EvdevFfi.instance;
    final cPath = path.toNativeUtf8();
    try {
      final fd = lib.open(cPath, _oRdonly | _oNonblock);
      if (fd < 0) {
        throw FileSystemException('Cannot open evdev node', path);
      }
      return EvdevDevice._(lib, path, fd);
    } finally {
      malloc.free(cPath);
    }
  }

  /// Waits up to [timeout] for the device to become readable, then drains all
  /// currently available complete events. Returns an empty list on timeout.
  ///
  /// Partial trailing bytes (a record split across two reads) are buffered and
  /// completed on the next call.
  List<InputEvent> readAvailable(Duration timeout) {
    if (!isOpen) return const [];
    final pollFd = malloc<_PollFd>();
    final buf = malloc<ffi.Uint8>(kInputEventSize * 64);
    try {
      pollFd.ref
        ..fd = _fd
        ..events = pollin
        ..revents = 0;
      final ready = _ffi.poll(pollFd, 1, timeout.inMilliseconds);
      if (ready <= 0) return const [];
      if ((pollFd.ref.revents & pollin) == 0) return const [];

      final events = <InputEvent>[];
      while (true) {
        final n = _ffi.read(_fd, buf, kInputEventSize * 64);
        if (n <= 0) break; // EAGAIN / EOF: nothing more right now.
        _decodeInto(buf.asTypedList(n), events);
        if (n < kInputEventSize * 64) break;
      }
      return events;
    } finally {
      malloc.free(pollFd);
      malloc.free(buf);
    }
  }

  final BytesBuilder _carry = BytesBuilder(copy: false);

  void _decodeInto(Uint8List raw, List<InputEvent> out) {
    // Prepend any carried-over partial record.
    Uint8List data;
    if (_carry.isEmpty) {
      data = raw;
    } else {
      final carried = _carry.takeBytes();
      final merged = Uint8List(carried.length + raw.length)
        ..setRange(0, carried.length, carried)
        ..setRange(carried.length, carried.length + raw.length, raw);
      data = merged;
    }

    final view = ByteData.sublistView(data);
    var offset = 0;
    while (offset + kInputEventSize <= data.length) {
      // type/code are u16 LE at +16/+18, value is s32 LE at +20.
      final type = view.getUint16(offset + 16, Endian.little);
      final code = view.getUint16(offset + 18, Endian.little);
      final value = view.getInt32(offset + 20, Endian.little);
      out.add(InputEvent(type, code, value));
      offset += kInputEventSize;
    }
    if (offset < data.length) {
      _carry.add(Uint8List.sublistView(data, offset));
    }
  }

  void close() {
    if (_fd >= 0) {
      _ffi.close(_fd);
      _fd = -1;
    }
  }
}

/// Resolved libc symbols, loaded once.
class _EvdevFfi {
  _EvdevFfi._(this.open, this.read, this.close, this.poll);

  final _OpenDart open;
  final _ReadDart read;
  final _CloseDart close;
  final _PollDart poll;

  static _EvdevFfi? _cached;
  static _EvdevFfi get instance {
    final c = _cached;
    if (c != null) return c;
    if (!Platform.isLinux) {
      throw UnsupportedError('evdev input is only supported on Linux.');
    }
    final libc = ffi.DynamicLibrary.process();
    return _cached = _EvdevFfi._(
      libc.lookupFunction<_OpenNative, _OpenDart>('open'),
      libc.lookupFunction<_ReadNative, _ReadDart>('read'),
      libc.lookupFunction<_CloseNative, _CloseDart>('close'),
      libc.lookupFunction<_PollNative, _PollDart>('poll'),
    );
  }
}
