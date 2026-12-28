// Procedural interface sounds, modelled on the console HOME menu: a short
// woody tick for the cursor, a muffled bump at the end of a list, rising and
// falling "pops" for confirm/back, a bright bell arpeggio when software
// starts, a two-note chime for the Guide menu and a filtered air swish for
// L/R. Everything is rendered once at startup from a few oscillators, noise
// and a small room reverb; no audio asset is bundled.
//
// Pure Dart (no Flutter) so `dart run tool/play_sounds.dart` can audition it.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:launcher_audio/src/sound_effect.dart';

/// Default output rate: HDMI sinks run natively at 48 kHz.
const int kSoundSampleRate = 48000;

/// Renders [effect] as mono float samples in [-1, 1].
Float32List renderSoundEffect(SoundEffect effect) {
  final synth = _Synth(kSoundSampleRate);
  final samples = switch (effect) {
    SoundEffect.move => synth.tick(),
    SoundEffect.boundary => synth.bump(),
    SoundEffect.select => synth.pop(rising: true),
    SoundEffect.back => synth.pop(rising: false),
    SoundEffect.launch => synth.launch(),
    SoundEffect.menuOpen => synth.chime(const [1567.98, 2093.0]),
    SoundEffect.menuClose => synth.chime(const [2093.0, 1567.98], gain: .8),
    SoundEffect.section => synth.swish(),
    SoundEffect.startup => synth.startup(),
  };
  return Float32List.fromList(samples);
}

class _Synth {
  _Synth(this.rate);

  final int rate;

  // Deterministic noise: identical clips on every start.
  final _random = math.Random(0x5C17C4);

  Float64List _buffer(double seconds) => Float64List((seconds * rate).ceil());

  double _noise() => _random.nextDouble() * 2 - 1;

  /// Short attack then exponential decay of time constant [tau] seconds.
  double _envelope(double t, {required double attack, required double tau}) {
    if (t < 0) return 0;
    if (t < attack) return t / attack;
    return math.exp(-(t - attack) / tau);
  }

  /// Adds a sine whose frequency glides exponentially from [from] to [to]
  /// during [glide] seconds, with optional harmonics `(ratio, gain)`.
  void _tone(
    Float64List out, {
    required double start,
    required double from,
    double? to,
    double glide = .001,
    required double attack,
    required double tau,
    double gain = 1,
    List<(double, double)> partials = const [(1, 1)],
  }) {
    final first = (start * rate).round();
    final phases = List<double>.filled(partials.length, 0);
    for (var i = first; i < out.length; i++) {
      final t = (i - first) / rate;
      final env = _envelope(t, attack: attack, tau: tau);
      if (t > attack && env < 1e-4) break;
      final progress = (t / glide).clamp(0.0, 1.0);
      final f = to == null ? from : from * math.pow(to / from, progress);
      var sample = 0.0;
      for (var p = 0; p < partials.length; p++) {
        final (ratio, partialGain) = partials[p];
        phases[p] += 2 * math.pi * f * ratio / rate;
        // Upper partials of a struck object die out faster.
        sample += math.sin(phases[p]) * partialGain * math.pow(env, ratio - 1);
      }
      out[i] += sample * env * gain;
    }
  }

  /// Adds a burst of high-passed noise: the "contact" of a click.
  void _click(
    Float64List out, {
    required double tau,
    double gain = 1,
    double highPass = 2500,
  }) {
    final hp = _OnePole.highPass(highPass, rate);
    for (var i = 0; i < out.length; i++) {
      final t = i / rate;
      final env = _envelope(t, attack: .0003, tau: tau);
      if (t > .001 && env < 1e-4) break;
      out[i] += hp.process(_noise()) * env * gain;
    }
  }

  /// Cursor move: a tiny, dry, slightly woody tick.
  Float64List tick() {
    final out = _buffer(.05);
    _tone(
      out,
      start: 0,
      from: 2350,
      to: 2150,
      glide: .012,
      attack: .0004,
      tau: .0065,
      partials: const [(1, 1), (2.01, .22), (3.4, .08)],
    );
    _tone(out, start: 0, from: 1180, attack: .0004, tau: .004, gain: .35);
    _click(out, tau: .0009, gain: .45, highPass: 3200);
    return _finish(out, peak: .42);
  }

  /// End of list: a muffled, low "bonk" with a falling pitch.
  Float64List bump() {
    final out = _buffer(.14);
    _tone(
      out,
      start: 0,
      from: 210,
      to: 118,
      glide: .06,
      attack: .0015,
      tau: .03,
      partials: const [(1, 1), (2, .32), (3, .1)],
    );
    _click(out, tau: .0012, gain: .18, highPass: 900);
    final lp = _OnePole.lowPass(1400, rate);
    for (var i = 0; i < out.length; i++) {
      out[i] = lp.process(out[i]);
    }
    return _finish(out, peak: .6);
  }

  /// Confirm (rising) or back (falling): a round bubble "pop".
  Float64List pop({required bool rising}) {
    final out = _buffer(.12);
    _tone(
      out,
      start: 0,
      from: rising ? 640 : 1150,
      to: rising ? 1480 : 540,
      glide: rising ? .032 : .045,
      attack: .0012,
      tau: rising ? .028 : .03,
      partials: const [(1, 1), (2, .18)],
    );
    _click(out, tau: .0008, gain: .2, highPass: 2800);
    return _finish(out, peak: rising ? .5 : .42, reverb: .08);
  }

  /// Software start: shimmering bell arpeggio over a soft rising swoosh.
  Float64List launch() {
    final out = _buffer(1.1);
    const notes = [1318.51, 1975.53, 2637.02, 3951.07];
    for (var i = 0; i < notes.length; i++) {
      _tone(
        out,
        start: i * .058,
        from: notes[i],
        attack: .002,
        tau: .16 + i * .05,
        gain: 1 - i * .12,
        partials: const [(1, 1), (2.0, .22), (3.01, .08), (4.2, .03)],
      );
    }
    _sweptNoise(
      out,
      start: 0,
      length: .34,
      from: 700,
      to: 3600,
      attack: .2,
      gain: .16,
    );
    return _finish(out, peak: .55, reverb: .24);
  }

  /// Guide menu: two quick bell notes, ascending to open.
  Float64List chime(List<double> notes, {double gain = 1}) {
    final out = _buffer(.42);
    for (var i = 0; i < notes.length; i++) {
      _tone(
        out,
        start: i * .062,
        from: notes[i],
        attack: .0015,
        tau: .075,
        partials: const [(1, 1), (2.0, .16), (3.0, .05)],
      );
    }
    _click(out, tau: .0008, gain: .25, highPass: 3500);
    return _finish(out, peak: .46 * gain, reverb: .14);
  }

  /// Startup: a gentle, warm two-note chime (fifth interval).
  Float64List startup() {
    final out = _buffer(.75);
    const notes = [783.99, 1174.66]; // G5 -> D6
    for (var i = 0; i < notes.length; i++) {
      _tone(
        out,
        start: i * .11,
        from: notes[i],
        attack: .004,
        tau: .22 + i * .1,
        gain: i == 0 ? .85 : 1.0,
        partials: const [(1, 1), (2.0, .14), (3.0, .04)],
      );
    }
    return _finish(out, peak: .44, reverb: .2);
  }

  /// L/R: a short band-passed air swish with a soft tick on top.
  Float64List swish() {
    final out = _buffer(.18);
    _sweptNoise(
      out,
      start: 0,
      length: .15,
      from: 1600,
      to: 5200,
      attack: .035,
      gain: 1,
    );
    _tone(out, start: .03, from: 2400, attack: .0004, tau: .006, gain: .25);
    return _finish(out, peak: .32);
  }

  void _sweptNoise(
    Float64List out, {
    required double start,
    required double length,
    required double from,
    required double to,
    required double attack,
    required double gain,
  }) {
    final first = (start * rate).round();
    final count = math.min(out.length - first, (length * rate).round());
    final filter = _StateVariable(rate);
    for (var n = 0; n < count; n++) {
      final progress = n / count;
      final t = n / rate;
      final env = t < attack
          ? math.sin(t / attack * math.pi / 2)
          : math.pow(1 - (t - attack) / (length - attack), 2).toDouble();
      final cutoff = from * math.pow(to / from, progress);
      out[first + n] +=
          filter.bandPass(_noise(), cutoff.toDouble(), .9) * env * gain;
    }
  }

  /// Optional room reverb, a click-free fade-out and peak normalisation.
  Float64List _finish(
    Float64List out, {
    required double peak,
    double reverb = 0,
  }) {
    if (reverb > 0) _Room(rate).apply(out, wet: reverb);
    final fade = math.min(out.length, (rate * .004).round());
    for (var i = 0; i < fade; i++) {
      out[out.length - 1 - i] *= i / fade;
    }
    var max = 0.0;
    for (final sample in out) {
      max = math.max(max, sample.abs());
    }
    if (max > 0) {
      final gain = peak / max;
      for (var i = 0; i < out.length; i++) {
        out[i] *= gain;
      }
    }
    return out;
  }
}

class _OnePole {
  _OnePole._(this._a, this._highPass);

  factory _OnePole.lowPass(double cutoff, int rate) =>
      _OnePole._(math.exp(-2 * math.pi * cutoff / rate), false);

  factory _OnePole.highPass(double cutoff, int rate) =>
      _OnePole._(math.exp(-2 * math.pi * cutoff / rate), true);

  final double _a;
  final bool _highPass;
  var _state = 0.0;

  double process(double x) {
    _state = (1 - _a) * x + _a * _state;
    return _highPass ? x - _state : _state;
  }
}

/// Chamberlin state-variable filter, used as a sweepable band-pass.
class _StateVariable {
  _StateVariable(this.rate);

  final int rate;
  var _low = 0.0;
  var _band = 0.0;

  double bandPass(double x, double cutoff, double damping) {
    final f = 2 * math.sin(math.pi * math.min(cutoff, rate / 6) / rate);
    _low += f * _band;
    final high = x - _low - damping * _band;
    _band += f * high;
    return _band;
  }
}

/// Small Schroeder room: four damped combs into two all-passes.
class _Room {
  _Room(this.rate);

  final int rate;

  void apply(Float64List out, {required double wet}) {
    const combDelays = [.0297, .0371, .0411, .0437];
    const allPassDelays = [.005, .0017];
    final dry = Float64List.fromList(out);
    final tail = Float64List(out.length);
    for (final delay in combDelays) {
      final length = (delay * rate).round();
      final line = Float64List(length);
      var index = 0;
      var damped = 0.0;
      for (var i = 0; i < out.length; i++) {
        final delayed = line[index];
        damped = delayed * .7 + damped * .3;
        line[index] = dry[i] + damped * .72;
        index = (index + 1) % length;
        tail[i] += delayed / combDelays.length;
      }
    }
    for (final delay in allPassDelays) {
      final length = (delay * rate).round();
      final line = Float64List(length);
      var index = 0;
      for (var i = 0; i < out.length; i++) {
        final delayed = line[index];
        final input = tail[i];
        final output = -.7 * input + delayed;
        line[index] = input + .7 * output;
        index = (index + 1) % length;
        tail[i] = output;
      }
    }
    for (var i = 0; i < out.length; i++) {
      out[i] = dry[i] + tail[i] * wet * 3;
    }
  }
}
