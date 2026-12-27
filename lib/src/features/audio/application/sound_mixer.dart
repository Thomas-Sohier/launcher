import 'dart:math' as math;
import 'dart:typed_data';

import 'package:switch_launcher/src/features/audio/application/sound_synth.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';

/// Mixes pre-rendered mono clips into signed 16-bit blocks.
///
/// Pure Dart with no Flutter or FFI import: the audio worker isolate and
/// `tool/play_sounds.dart` drive it, and tests exercise it directly.
class SoundMixer {
  SoundMixer(
    Map<SoundEffect, Float32List> clips, {
    double volume = 1,
    this.maxVoices = 6,
    int sampleRate = kSoundSampleRate,
  }) : assert(maxVoices > 0),
       _clips = Map.unmodifiable(clips),
       _restartFrames =
           sampleRate *
           _restartWindow.inMicroseconds ~/
           Duration.microsecondsPerSecond {
    this.volume = volume;
  }

  static const Duration _restartWindow = Duration(milliseconds: 25);

  /// Output stays linear below this level, then bends smoothly towards full
  /// scale so stacked voices saturate instead of wrapping or hard clipping.
  static const double _knee = .7;

  final Map<SoundEffect, Float32List> _clips;
  final int _restartFrames;
  final int maxVoices;
  final List<_Voice> _voices = [];
  Float32List _mix = Float32List(0);
  double _volume = 1;

  double get volume => _volume;
  set volume(double value) => _volume = value.isNaN ? 0 : value.clamp(0, 1);

  /// Whether at least one voice is still playing.
  bool get active => _voices.isNotEmpty;

  int get voiceCount => _voices.length;

  /// Starts [effect]. Re-triggering an effect still in its first few
  /// milliseconds restarts it instead of stacking an almost in-phase copy
  /// (key repeat would otherwise double the level). The oldest voice is
  /// dropped beyond [maxVoices].
  void trigger(SoundEffect effect) {
    final clip = _clips[effect];
    if (clip == null || clip.isEmpty) return;

    for (var i = _voices.length - 1; i >= 0; i--) {
      final voice = _voices[i];
      if (voice.effect == effect && voice.position < _restartFrames) {
        voice.position = 0;
        _voices
          ..removeAt(i)
          ..add(voice);
        return;
      }
    }
    if (_voices.length >= maxVoices) _voices.removeAt(0);
    _voices.add(_Voice(effect, clip));
  }

  /// Silences every voice immediately.
  void stopAll() => _voices.clear();

  /// Fills [out] with the next mono frames, silence when idle, and advances
  /// or retires the voices.
  void render(Int16List out) {
    final frames = out.length;
    if (_voices.isEmpty) {
      out.fillRange(0, frames, 0);
      return;
    }
    if (_mix.length < frames) _mix = Float32List(frames);
    final mix = _mix..fillRange(0, frames, 0);

    for (final voice in _voices) {
      final clip = voice.clip;
      final count = math.min(frames, clip.length - voice.position);
      for (var i = 0; i < count; i++) {
        mix[i] += clip[voice.position + i];
      }
      voice.position += count;
    }
    _voices.removeWhere((voice) => voice.position >= voice.clip.length);

    for (var i = 0; i < frames; i++) {
      out[i] = (_softClip(mix[i] * _volume) * 32767).round();
    }
  }

  static double _softClip(double x) {
    final magnitude = x.abs();
    if (magnitude <= _knee) return x;
    // Unit slope at the knee, asymptotic to full scale.
    final over = (magnitude - _knee) / (1 - _knee);
    final shaped = _knee + (1 - _knee) * _tanh(over);
    return x < 0 ? -shaped : shaped;
  }

  static double _tanh(double x) {
    if (x > 10) return 1;
    final e = math.exp(2 * x);
    return (e - 1) / (e + 1);
  }
}

class _Voice {
  _Voice(this.effect, this.clip);

  final SoundEffect effect;
  final Float32List clip;
  int position = 0;
}
