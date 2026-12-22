// Layer 0 — kernel notifications over netlink sockets via dart:ffi.
//
// Two multicast channels, both readable by an unprivileged process:
// - NETLINK_ROUTE, link + IPv4/IPv6 route groups: a cable plugged or
//   unplugged, an interface up or down, a default route added or removed;
// - NETLINK_KOBJECT_UEVENT, group 1: the kernel's uevents, as
//   `udevadm monitor --kernel` shows them (device added, removed, changed).
//
// [NetlinkSocket] is the blocking primitive. [KernelEvents] runs it on a
// worker isolate that sleeps in poll() without timeout while nothing happens,
// and is woken for shutdown through an eventfd.

import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:launcher_linux_ffi/src/fd_wait.dart';
import 'package:launcher_linux_ffi/src/libc.dart';

const int _afNetlink = 16;
const int _sockRaw = 3;
const int _sockNonblock = 0x800;
const int _sockCloexec = 0x80000;
const int _netlinkRoute = 0;
const int _netlinkKobjectUevent = 15;
const int _rtmgrpLink = 0x1;
const int _rtmgrpIpv4Route = 0x40;
const int _rtmgrpIpv6Route = 0x400;
const int _ueventKernelGroup = 0x1;
const int _msgDontwait = 0x40;
const int _eIntr = 4;
const int _eAgain = 11;
const int _eNobufs = 105;
// A uevent is at most 2 KiB of environment; route notifications are smaller
// than a page. Dumps are never requested.
const int _bufferSize = 32 * 1024;

/// What a [NetlinkSocket] listens to.
enum NetlinkChannel {
  /// Links and IPv4/IPv6 routes (NETLINK_ROUTE).
  route,

  /// Kernel uevents (NETLINK_KOBJECT_UEVENT).
  uevent,
}

class NetlinkException implements Exception {
  const NetlinkException(this.message, {this.errno});

  final String message;
  final int? errno;

  @override
  String toString() =>
      'NetlinkException: $message${errno == null ? '' : ' (errno $errno)'}';
}

/// One kernel uevent: an `ACTION@DEVPATH` header, then NUL-separated
/// `KEY=VALUE` fields.
class KernelUevent {
  const KernelUevent({
    required this.action,
    required this.devpath,
    required this.properties,
  });

  final String action;
  final String devpath;
  final Map<String, String> properties;

  String? get subsystem => properties['SUBSYSTEM'];

  /// Null for anything that is not a kernel uevent, such as udev's own
  /// `libudev` messages.
  static KernelUevent? parse(Uint8List datagram) {
    final fields = utf8.decode(datagram, allowMalformed: true).split('\x00');
    final header = fields.first;
    final at = header.indexOf('@');
    if (at <= 0) return null;
    final properties = <String, String>{
      for (final field in fields.skip(1))
        if (field.indexOf('=') case final equals when equals > 0)
          field.substring(0, equals): field.substring(equals + 1),
    };
    return KernelUevent(
      action: properties['ACTION'] ?? header.substring(0, at),
      devpath: properties['DEVPATH'] ?? header.substring(at + 1),
      properties: Map.unmodifiable(properties),
    );
  }
}

/// A netlink socket subscribed to [channel]. Owns its descriptor and buffers;
/// close it after use. [wait] blocks: call it from a worker isolate.
class NetlinkSocket {
  NetlinkSocket._(this._ffi, this.channel, this._fd)
      : _buffer = malloc<ffi.Uint8>(_bufferSize),
        _sender = malloc<_SockaddrNl>(),
        _senderLength = malloc<ffi.Uint32>();

  final _NetlinkFfi _ffi;
  final NetlinkChannel channel;
  int _fd;
  final ffi.Pointer<ffi.Uint8> _buffer;
  final ffi.Pointer<_SockaddrNl> _sender;
  final ffi.Pointer<ffi.Uint32> _senderLength;
  final FdPoller _poller = FdPoller();

  bool get isOpen => _fd >= 0;

  static NetlinkSocket open(NetlinkChannel channel) {
    final lib = _NetlinkFfi.instance;
    final (protocol, groups) = switch (channel) {
      NetlinkChannel.route => (
          _netlinkRoute,
          _rtmgrpLink | _rtmgrpIpv4Route | _rtmgrpIpv6Route,
        ),
      NetlinkChannel.uevent => (_netlinkKobjectUevent, _ueventKernelGroup),
    };
    final fd = lib.socket(
        _afNetlink, _sockRaw | _sockNonblock | _sockCloexec, protocol);
    if (fd < 0) {
      throw NetlinkException('Cannot open the ${channel.name} netlink socket',
          errno: lib.errno);
    }
    final address = calloc<_SockaddrNl>();
    try {
      address.ref
        ..family = _afNetlink
        ..groups = groups;
      if (lib.bind(fd, address.cast(), ffi.sizeOf<_SockaddrNl>()) < 0) {
        final errno = lib.errno;
        lib.close(fd);
        throw NetlinkException(
            'Cannot subscribe to the ${channel.name} netlink groups',
            errno: errno);
      }
    } finally {
      calloc.free(address);
    }
    return NetlinkSocket._(lib, channel, fd);
  }

  /// Waits up to [timeout] for a message; whether one is ready.
  bool wait(Duration timeout) => _isReady(_poll([_fd], timeout));

  /// Sleeps until a message arrives, or until [wake] is signalled. False once
  /// woken.
  bool _waitOrWake(WakeSignal wake) {
    while (true) {
      final ready = _poll([_fd, wake.fd], null);
      if (ready.readable.contains(wake.fd)) return false;
      if (_isReady(ready)) return true;
    }
  }

  FdReadiness _poll(List<int> fds, Duration? timeout) {
    if (!isOpen) throw StateError('Cannot poll a closed netlink socket.');
    try {
      return _poller.wait(fds, timeout: timeout);
    } on FdException catch (error) {
      throw NetlinkException('Cannot poll the netlink socket',
          errno: error.errno);
    }
  }

  /// An error alone means an overrun: [receive] reports it.
  bool _isReady(FdReadiness ready) =>
      ready.readable.contains(_fd) || ready.failed.contains(_fd);

  /// Every message queued, without blocking. [overflowed] when the kernel
  /// dropped some because the socket buffer was full: whatever they described
  /// must then be read again.
  ({List<Uint8List> messages, bool overflowed}) receive() {
    if (!isOpen) throw StateError('Cannot read a closed netlink socket.');
    final messages = <Uint8List>[];
    var overflowed = false;
    while (true) {
      _senderLength.value = ffi.sizeOf<_SockaddrNl>();
      final length = _ffi.recvfrom(_fd, _buffer.cast(), _bufferSize,
          _msgDontwait, _sender.cast(), _senderLength);
      if (length < 0) {
        final errno = _ffi.errno;
        if (errno == _eAgain) break;
        if (errno == _eIntr) continue;
        if (errno == _eNobufs) {
          overflowed = true;
          continue;
        }
        throw NetlinkException('Cannot read the netlink socket', errno: errno);
      }
      if (length == 0) break;
      // Only the kernel (port 0) speaks on these groups.
      if (_sender.ref.pid != 0) continue;
      messages.add(Uint8List.fromList(_buffer.asTypedList(length)));
    }
    return (messages: messages, overflowed: overflowed);
  }

  void close() {
    if (_fd < 0) return;
    _ffi.close(_fd);
    _fd = -1;
    malloc
      ..free(_buffer)
      ..free(_sender)
      ..free(_senderLength);
    _poller.dispose();
  }
}

/// Kernel notifications as streams, each read on its own worker isolate while
/// listened to. A stream fails with a [NetlinkException] (or an
/// [UnsupportedError] off Linux) when its socket cannot be used, then closes.
abstract final class KernelEvents {
  /// One event per burst of link or route changes, including when some were
  /// lost: the network state should be read again.
  static Stream<void> networkChanges() => _watch(NetlinkChannel.route, null);

  /// One event per burst of uevents from [subsystem] (`power_supply`…),
  /// including when some were lost.
  static Stream<void> deviceChanges(String subsystem) =>
      _watch(NetlinkChannel.uevent, subsystem);
}

Stream<void> _watch(NetlinkChannel channel, String? subsystem) {
  _NetlinkWorker? worker;
  late final StreamController<void> controller;
  controller = StreamController<void>(
    onListen: () =>
        worker = _NetlinkWorker.start(channel, subsystem, controller),
    onCancel: () => worker?.stop(),
  );
  return controller.stream;
}

class _NetlinkWorker {
  _NetlinkWorker._(this._wake, this._messages, this._exit);

  static const _stopTimeout = Duration(seconds: 2);

  final WakeSignal _wake;
  final ReceivePort _messages;
  final ReceivePort _exit;
  final _exited = Completer<void>();
  late final Future<void> _spawned;

  static _NetlinkWorker? start(
    NetlinkChannel channel,
    String? subsystem,
    StreamController<void> out,
  ) {
    final WakeSignal wake;
    try {
      wake = WakeSignal();
    } catch (error, stack) {
      out
        ..addError(error, stack)
        ..close();
      return null;
    }
    final worker = _NetlinkWorker._(wake, ReceivePort(), ReceivePort());
    worker._messages.listen((message) {
      if (message is NetlinkException) {
        out.addError(message);
      } else {
        out.add(null);
      }
    });
    worker._exit.listen((_) {
      worker._finish();
      out.close();
    });
    worker._spawned = Isolate.spawn(
      _netlinkWorkerMain,
      (worker._messages.sendPort, channel, subsystem, wake.fd),
      onExit: worker._exit.sendPort,
      debugName: 'netlink-${channel.name}',
    ).then<void>((_) {}, onError: (Object error, StackTrace stack) {
      out
        ..addError(error, stack)
        ..close();
      worker._finish();
    });
    return worker;
  }

  Future<void> stop() async {
    await _spawned;
    if (_exited.isCompleted) return;
    _wake.signal();
    // A worker that never wakes keeps its descriptor: closing it under a
    // running poll() could hand the number to another file.
    await _exited.future.timeout(_stopTimeout, onTimeout: () {});
  }

  void _finish() {
    if (_exited.isCompleted) return;
    _exited.complete();
    _messages.close();
    _exit.close();
    _wake.close();
  }
}

/// Worker entry point: sends `null` per relevant burst, or the
/// [NetlinkException] that ended it.
void _netlinkWorkerMain((SendPort, NetlinkChannel, String?, int) args) {
  final (port, channel, subsystem, wakeFd) = args;
  final wake = WakeSignal.attach(wakeFd);
  final NetlinkSocket socket;
  try {
    socket = NetlinkSocket.open(channel);
  } on NetlinkException catch (error) {
    port.send(error);
    return;
  }
  try {
    while (socket._waitOrWake(wake)) {
      final (:messages, :overflowed) = socket.receive();
      final relevant = overflowed ||
          (subsystem == null
              ? messages.isNotEmpty
              : messages
                  .any((m) => KernelUevent.parse(m)?.subsystem == subsystem));
      if (relevant) port.send(null);
    }
  } on NetlinkException catch (error) {
    port.send(error);
  } finally {
    socket.close();
  }
}

final class _SockaddrNl extends ffi.Struct {
  @ffi.Uint16()
  external int family;
  @ffi.Uint16()
  external int pad;
  @ffi.Uint32()
  external int pid;
  @ffi.Uint32()
  external int groups;
}

typedef _SocketNative = ffi.Int32 Function(ffi.Int32, ffi.Int32, ffi.Int32);
typedef _SocketDart = int Function(int, int, int);

typedef _BindNative = ffi.Int32 Function(
    ffi.Int32, ffi.Pointer<ffi.Void>, ffi.Uint32);
typedef _BindDart = int Function(int, ffi.Pointer<ffi.Void>, int);

typedef _RecvfromNative = ffi.IntPtr Function(ffi.Int32, ffi.Pointer<ffi.Void>,
    ffi.Size, ffi.Int32, ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Uint32>);
typedef _RecvfromDart = int Function(int, ffi.Pointer<ffi.Void>, int, int,
    ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Uint32>);

typedef _CloseNative = ffi.Int32 Function(ffi.Int32);
typedef _CloseDart = int Function(int);

typedef _ErrnoLocationNative = ffi.Pointer<ffi.Int32> Function();
typedef _ErrnoLocationDart = ffi.Pointer<ffi.Int32> Function();

class _NetlinkFfi {
  _NetlinkFfi._(
      this.socket, this.bind, this.recvfrom, this.close, this._errnoLocation);

  final _SocketDart socket;
  final _BindDart bind;
  final _RecvfromDart recvfrom;
  final _CloseDart close;
  final _ErrnoLocationDart _errnoLocation;

  int get errno => _errnoLocation().value;

  static _NetlinkFfi? _cached;
  static _NetlinkFfi get instance {
    final cached = _cached;
    if (cached != null) return cached;
    if (!Platform.isLinux) {
      throw UnsupportedError('Netlink is only supported on Linux.');
    }
    final libc = openLibc();
    // recvfrom never blocks (MSG_DONTWAIT): as a leaf call, errno is read
    // right after it.
    return _cached = _NetlinkFfi._(
      libc.lookupFunction<_SocketNative, _SocketDart>('socket', isLeaf: true),
      libc.lookupFunction<_BindNative, _BindDart>('bind', isLeaf: true),
      libc.lookupFunction<_RecvfromNative, _RecvfromDart>('recvfrom',
          isLeaf: true),
      libc.lookupFunction<_CloseNative, _CloseDart>('close', isLeaf: true),
      libc.lookupFunction<_ErrnoLocationNative, _ErrnoLocationDart>(
          '__errno_location',
          isLeaf: true),
    );
  }
}
