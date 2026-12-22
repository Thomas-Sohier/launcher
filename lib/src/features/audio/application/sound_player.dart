import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:switch_launcher/src/features/audio/application/sound_mixer.dart';
import 'package:switch_launcher/src/features/audio/application/sound_output_port.dart';
import 'package:switch_launcher/src/features/audio/application/sound_synth.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/shared/logging/launcher_logging.dart';

// Worker protocol, kept to plain values:
//   int     index into SoundEffect.values to play
//   double  new volume in [0, 1]
//   String  one of the commands below
const String _stopCommand = 'stop';
const String _disposeCommand = 'dispose';

/// ~10 ms per write: short enough for a responsive mix, long enough to keep
/// the wake-up rate low.
const int _chunkFrames = kSoundSampleRate ~/ 100;
const Duration _bufferLatency = Duration(milliseconds: 40);

/// Silence keeps streaming this long after the last sound: HDMI sinks that
/// power down between streams would otherwise swallow the next click, and a
/// clip shorter than the ALSA start threshold still gets pushed out.
const Duration _keepAlive = Duration(milliseconds: 2500);
const Duration _reopenDelay = Duration(seconds: 5);
const Duration _startTimeout = Duration(seconds: 5);
const Duration _exitTimeout = Duration(milliseconds: 500);

/// Fire-and-forget interface sounds.
///
/// Clips are synthesised and mixed on a worker isolate that owns the
/// [SoundOutputPort] stream, so [play] costs one port message on the UI
/// isolate. Audio is best-effort: a missing device, library or platform leaves
/// every call a silent no-op, never an exception. Without an [output], the
/// instance stays silent.
class SoundEffects {
  SoundEffects({SoundOutputPort output = const UnsupportedSoundOutput()})
    : _output = output;

  final SoundOutputPort _output;
  bool enabled = true;
  double _volume = .7;

  Future<void>? _starting;
  Isolate? _isolate;
  SendPort? _worker;
  final Completer<void> _exited = Completer();
  bool _disposed = false;

  double get volume => _volume;
  set volume(double value) {
    _volume = value.isNaN ? 0 : value.clamp(0, 1);
    _worker?.send(_volume);
  }

  /// Whether the worker is running with an open audio device.
  bool get isAvailable => _worker != null;

  /// Starts the audio worker, playing on the output [device]. Completes once
  /// the device is ready or audio has been given up on. Only the first call
  /// picks the device.
  Future<void> start({String device = 'default'}) =>
      _starting ??= _start(device);

  Future<void> _start(String device) async {
    if (_disposed) return;

    final handshake = ReceivePort();
    final errors = ReceivePort();
    final exit = ReceivePort();
    Isolate? isolate;
    try {
      isolate = await Isolate.spawn(
        _soundWorkerMain,
        (handshake.sendPort, _output, device, _volume),
        debugName: 'SoundEffects',
        onError: errors.sendPort,
        onExit: exit.sendPort,
      );
      errors.listen((error) => Log.audio.severe('Audio worker error: $error'));
      unawaited(
        exit.first.then((_) {
          _worker = null;
          errors.close();
          if (!_exited.isCompleted) _exited.complete();
        }),
      );

      final reply = await handshake.first.timeout(_startTimeout);
      if (reply is! SendPort) {
        Log.audio.warning('Sound effects disabled: $reply');
        return;
      }
      Log.audio.info('sound effects ready (device "$device")');
      _isolate = isolate;
      _worker = reply;
      if (_disposed) reply.send(_disposeCommand);
    } catch (error) {
      Log.audio.warning('Sound effects disabled: $error');
      isolate?.kill(priority: Isolate.immediate);
      if (isolate == null) {
        errors.close();
        exit.close();
      }
    } finally {
      handshake.close();
    }
  }

  /// Plays [effect], mixed over any sound still ringing. Never throws.
  void play(SoundEffect effect) {
    if (!enabled) return;
    _worker?.send(effect.index);
  }

  /// Cuts every sound currently playing.
  void stopAll() => _worker?.send(_stopCommand);

  /// Closes the device and stops the worker, forcing it after a short grace
  /// period. The instance cannot be restarted.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _starting;

    final isolate = _isolate;
    final worker = _worker;
    _isolate = null;
    _worker = null;
    if (isolate == null) return;

    worker?.send(_disposeCommand);
    try {
      await _exited.future.timeout(_exitTimeout);
    } on TimeoutException {
      isolate.kill(priority: Isolate.immediate);
    }
  }
}

/// Worker entry point: opens the device, renders the clips, then serves the
/// protocol. Replies with its command port, or an error description.
Future<void> _soundWorkerMain(
  (SendPort, SoundOutputPort, String, double) config,
) async {
  final (reply, output, device, volume) = config;
  // Dans l'isolate, seul stderr (journalctl) reçoit les logs du worker.
  LauncherLogging.attachStderrInIsolate();
  final commands = ReceivePort();
  final _SoundWorker worker;
  try {
    // The device goes first: an unavailable output gives up before the
    // clips are synthesised for nothing.
    final pcm = _openDevice(output, device);
    final mixer = SoundMixer({
      for (final effect in SoundEffect.values)
        effect: renderSoundEffect(effect),
    }, volume: volume);
    worker = _SoundWorker(output, device, mixer, pcm);
  } catch (error) {
    commands.close();
    reply.send('$error');
    return;
  }
  reply.send(commands.sendPort);

  await for (final message in commands) {
    switch (message) {
      case final int index when index >= 0 && index < SoundEffect.values.length:
        worker.play(SoundEffect.values[index]);
      case final double value:
        worker.mixer.volume = value;
      case _stopCommand:
        worker.mixer.stopAll();
      case _disposeCommand:
        commands.close();
    }
  }
  await worker.close();
}

SoundOutput _openDevice(SoundOutputPort output, String device) => output.open(
  device: device,
  sampleRate: kSoundSampleRate,
  latency: _bufferLatency,
);

class _SoundWorker {
  _SoundWorker(this.output, this.device, this.mixer, this._pcm);

  final SoundOutputPort output;
  final String device;
  final SoundMixer mixer;
  SoundOutput? _pcm;
  final Int16List _chunk = Int16List(_chunkFrames);
  final Stopwatch _sinceLastSound = Stopwatch();
  final Stopwatch _sinceFailure = Stopwatch();
  Future<void>? _pump;
  bool _closing = false;

  void play(SoundEffect effect) {
    if (_closing || !_ensureDevice()) return;
    mixer.trigger(effect);
    _sinceLastSound
      ..reset()
      ..start();
    _pump ??= _run().whenComplete(() => _pump = null);
  }

  /// Reopens the device after a failure (unplugged HDMI sink, suspended
  /// card), at most once per [_reopenDelay].
  bool _ensureDevice() {
    if (_pcm != null) return true;
    if (_sinceFailure.isRunning && _sinceFailure.elapsed < _reopenDelay) {
      return false;
    }
    try {
      _pcm = _openDevice(output, device);
      _sinceFailure
        ..stop()
        ..reset();
      return true;
    } catch (error) {
      _fail('Cannot reopen audio device: $error');
      return false;
    }
  }

  /// Streams mixed chunks until the keep-alive expires. Each blocking write
  /// paces the loop at the device rate; yielding between chunks lets port
  /// messages reach [play] with at most one chunk of delay.
  Future<void> _run() async {
    while (!_closing &&
        (mixer.active || _sinceLastSound.elapsed < _keepAlive)) {
      final pcm = _pcm;
      if (pcm == null) return;
      try {
        mixer.render(_chunk);
        pcm.write(_chunk);
      } catch (error) {
        _fail('Audio write failed: $error');
        return;
      }
      await Future<void>.delayed(Duration.zero);
    }
    if (_closing) return;
    // Idle: release the queued silence; the next play restarts the stream.
    try {
      _pcm?.drop();
    } catch (error) {
      _fail('Audio drop failed: $error');
    }
  }

  void _fail(String reason) {
    Log.audio.warning(reason);
    mixer.stopAll();
    try {
      _pcm?.close();
    } catch (error) {
      Log.audio.fine('the failed output did not close', error);
    }
    _pcm = null;
    _sinceFailure
      ..reset()
      ..start();
  }

  Future<void> close() async {
    _closing = true;
    await _pump;
    _pcm?.close();
    _pcm = null;
  }
}
