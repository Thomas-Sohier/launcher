// Layer 0 — ALSA PCM playback via dart:ffi (libasound).

import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

const int _sndPcmStreamPlayback = 0;
// Opening non-blocking makes a busy hardware device fail with EBUSY instead
// of parking the caller in the kernel until it is released. Writes are
// switched back to blocking right after the open.
const int _sndPcmNonblock = 0x0001;
const int _sndPcmFormatS16Le = 2;
const int _sndPcmAccessRwInterleaved = 3;

typedef _PcmHandle = ffi.Pointer<ffi.Void>;

typedef _OpenNative = ffi.Int32 Function(
    ffi.Pointer<_PcmHandle>, ffi.Pointer<Utf8>, ffi.Int32, ffi.Int32);
typedef _OpenDart = int Function(
    ffi.Pointer<_PcmHandle>, ffi.Pointer<Utf8>, int, int);

typedef _SetParamsNative = ffi.Int32 Function(_PcmHandle, ffi.Int32, ffi.Int32,
    ffi.Uint32, ffi.Uint32, ffi.Int32, ffi.Uint32);
typedef _SetParamsDart = int Function(_PcmHandle, int, int, int, int, int, int);

typedef _NonblockNative = ffi.Int32 Function(_PcmHandle, ffi.Int32);
typedef _NonblockDart = int Function(_PcmHandle, int);

typedef _WriteiNative = ffi.Long Function(
    _PcmHandle, ffi.Pointer<ffi.Void>, ffi.UnsignedLong);
typedef _WriteiDart = int Function(_PcmHandle, ffi.Pointer<ffi.Void>, int);

typedef _RecoverNative = ffi.Int32 Function(_PcmHandle, ffi.Int32, ffi.Int32);
typedef _RecoverDart = int Function(_PcmHandle, int, int);

typedef _PcmNative = ffi.Int32 Function(_PcmHandle);
typedef _PcmDart = int Function(_PcmHandle);

typedef _StrerrorNative = ffi.Pointer<Utf8> Function(ffi.Int32);
typedef _StrerrorDart = ffi.Pointer<Utf8> Function(int);

/// A libasound call failed. [code] is the negative ALSA/errno result, or
/// null when libasound itself could not be loaded.
class AlsaException implements Exception {
  const AlsaException(this.message, {this.device, this.code});

  final String message;
  final String? device;
  final int? code;

  @override
  String toString() {
    final buffer = StringBuffer('AlsaException: $message');
    if (device != null) buffer.write(' (device "$device")');
    if (code != null) buffer.write(' [error $code]');
    return buffer.toString();
  }
}

/// Blocking interleaved S16_LE playback stream on an ALSA PCM device.
///
/// Owns the PCM handle and a reusable native sample buffer; no pointer
/// crosses this API. [write] blocks until the samples are queued, so use it
/// from a worker isolate. Always [close] after use.
class AlsaPlayback {
  AlsaPlayback._(
    this._ffi,
    this._pcm,
    this.device,
    this.sampleRate,
    this.channels,
  );

  final _AlsaFfi _ffi;
  _PcmHandle _pcm;
  final String device;
  final int sampleRate;
  final int channels;

  ffi.Pointer<ffi.Int16> _buffer = ffi.nullptr;
  int _capacity = 0;

  bool get isOpen => _pcm != ffi.nullptr;

  /// Opens [device] for playback of signed 16-bit interleaved frames.
  ///
  /// [latency] is the total buffer duration requested from ALSA; it bounds
  /// how far ahead of the speaker [write] can queue samples. Throws
  /// [AlsaException] with the libasound error text when the device cannot be
  /// opened or configured.
  static AlsaPlayback open({
    String device = 'default',
    int sampleRate = 48000,
    int channels = 1,
    Duration latency = const Duration(milliseconds: 40),
  }) {
    if (sampleRate <= 0) throw ArgumentError.value(sampleRate, 'sampleRate');
    if (channels <= 0) throw ArgumentError.value(channels, 'channels');
    if (latency <= Duration.zero) throw ArgumentError.value(latency, 'latency');

    final lib = _AlsaFfi.instance;
    final handleOut = malloc<_PcmHandle>();
    final cDevice = device.toNativeUtf8();
    try {
      final opened =
          lib.open(handleOut, cDevice, _sndPcmStreamPlayback, _sndPcmNonblock);
      if (opened < 0) {
        throw AlsaException('Cannot open PCM: ${lib.describe(opened)}',
            device: device, code: opened);
      }
      final pcm = handleOut.value;

      void fail(String step, int code) {
        lib.close(pcm);
        throw AlsaException('$step: ${lib.describe(code)}',
            device: device, code: code);
      }

      final blocking = lib.nonblock(pcm, 0);
      if (blocking < 0) fail('Cannot switch PCM to blocking mode', blocking);

      final configured = lib.setParams(
        pcm,
        _sndPcmFormatS16Le,
        _sndPcmAccessRwInterleaved,
        channels,
        sampleRate,
        1,
        latency.inMicroseconds,
      );
      if (configured < 0) {
        fail('Cannot configure PCM ($channels ch, $sampleRate Hz, S16_LE)',
            configured);
      }
      return AlsaPlayback._(lib, pcm, device, sampleRate, channels);
    } finally {
      malloc.free(cDevice);
      malloc.free(handleOut);
    }
  }

  /// Queues interleaved [frames] (`channels` samples per frame) and returns
  /// the number of frames written. Blocks while the device buffer is full.
  /// Underruns and suspends are recovered transparently.
  int write(Int16List frames) {
    _ensureOpen();
    if (frames.length % channels != 0) {
      throw ArgumentError.value(frames.length, 'frames',
          'Sample count must be a multiple of $channels channels.');
    }
    if (frames.isEmpty) return 0;

    if (frames.length > _capacity) {
      final next = malloc<ffi.Int16>(frames.length);
      if (_buffer != ffi.nullptr) malloc.free(_buffer);
      _buffer = next;
      _capacity = frames.length;
    }
    _buffer.asTypedList(frames.length).setAll(0, frames);

    final total = frames.length ~/ channels;
    var written = 0;
    while (written < total) {
      final result = _ffi.writei(
        _pcm,
        (_buffer + written * channels).cast<ffi.Void>(),
        total - written,
      );
      if (result >= 0) {
        written += result;
        continue;
      }
      // EPIPE (underrun), ESTRPIPE (suspend) and EINTR are recoverable.
      final recovered = _ffi.recover(_pcm, result, 1);
      if (recovered < 0) {
        throw AlsaException('Cannot write PCM: ${_ffi.describe(recovered)}',
            device: device, code: recovered);
      }
    }
    return written;
  }

  /// Discards queued frames immediately and leaves the stream ready for the
  /// next [write].
  void drop() {
    _ensureOpen();
    _check(_ffi.drop(_pcm), 'Cannot drop PCM');
    _check(_ffi.prepare(_pcm), 'Cannot prepare PCM');
  }

  /// Blocks until every queued frame has been played, then leaves the stream
  /// ready for the next [write].
  void drain() {
    _ensureOpen();
    final drained = _ffi.drain(_pcm);
    if (drained < 0) {
      _check(_ffi.recover(_pcm, drained, 1), 'Cannot drain PCM');
    }
    _check(_ffi.prepare(_pcm), 'Cannot prepare PCM');
  }

  void close() {
    if (!isOpen) return;
    _ffi.close(_pcm);
    _pcm = ffi.nullptr;
    if (_buffer != ffi.nullptr) malloc.free(_buffer);
    _buffer = ffi.nullptr;
    _capacity = 0;
  }

  void _ensureOpen() {
    if (!isOpen) throw StateError('AlsaPlayback is closed.');
  }

  void _check(int result, String step) {
    if (result < 0) {
      throw AlsaException('$step: ${_ffi.describe(result)}',
          device: device, code: result);
    }
  }
}

ffi.DynamicLibrary _openLibasound() {
  const candidates = ['libasound.so.2', 'libasound.so'];
  for (final name in candidates) {
    try {
      return ffi.DynamicLibrary.open(name);
    } on ArgumentError {
      // Not under this name: try the next one.
    }
  }
  throw const AlsaException(
      'libasound is not available (install the libasound2 package).');
}

class _AlsaFfi {
  _AlsaFfi._(
    this.open,
    this.setParams,
    this.nonblock,
    this.writei,
    this.recover,
    this.drop,
    this.drain,
    this.prepare,
    this.close,
    this._strerror,
  );

  final _OpenDart open;
  final _SetParamsDart setParams;
  final _NonblockDart nonblock;
  final _WriteiDart writei;
  final _RecoverDart recover;
  final _PcmDart drop;
  final _PcmDart drain;
  final _PcmDart prepare;
  final _PcmDart close;
  final _StrerrorDart _strerror;

  String describe(int code) => _strerror(code).toDartString();

  static _AlsaFfi? _cached;
  static _AlsaFfi get instance {
    final c = _cached;
    if (c != null) return c;
    if (!Platform.isLinux) {
      throw UnsupportedError('ALSA playback is only supported on Linux.');
    }

    final lib = _openLibasound();
    // Blocking calls (open, writei, drain) stay non-leaf so the VM can keep
    // collecting garbage while this isolate waits on the device.
    return _cached = _AlsaFfi._(
      lib.lookupFunction<_OpenNative, _OpenDart>('snd_pcm_open'),
      lib.lookupFunction<_SetParamsNative, _SetParamsDart>(
          'snd_pcm_set_params'),
      lib.lookupFunction<_NonblockNative, _NonblockDart>('snd_pcm_nonblock'),
      lib.lookupFunction<_WriteiNative, _WriteiDart>('snd_pcm_writei'),
      lib.lookupFunction<_RecoverNative, _RecoverDart>('snd_pcm_recover'),
      lib.lookupFunction<_PcmNative, _PcmDart>('snd_pcm_drop'),
      lib.lookupFunction<_PcmNative, _PcmDart>('snd_pcm_drain'),
      lib.lookupFunction<_PcmNative, _PcmDart>('snd_pcm_prepare'),
      lib.lookupFunction<_PcmNative, _PcmDart>('snd_pcm_close'),
      lib.lookupFunction<_StrerrorNative, _StrerrorDart>('snd_strerror',
          isLeaf: true),
    );
  }
}
