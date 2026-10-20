import 'dart:io';
import 'dart:typed_data';

import 'package:launcher_linux_ffi/alsa.dart';
import 'package:switch_launcher/src/features/audio/application/sound_synth.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';

const _usage = '''
Auditions the synthesised interface sounds without the launcher UI.

Usage: dart run tool/play_sounds.dart [options] [effect...]

  --device <name>  ALSA PCM to play on (default: "default")
  --wav <dir>      write 16-bit mono WAV files instead of playing
  -h, --help       show this help

Effects (all when omitted):''';

const _pause = Duration(milliseconds: 400);

Future<void> main(List<String> arguments) async {
  var device = 'default';
  String? wavDirectory;
  final effects = <SoundEffect>[];

  for (var i = 0; i < arguments.length; i++) {
    final argument = arguments[i];
    switch (argument) {
      case '-h' || '--help':
        _printUsage(stdout);
        return;
      case '--device' || '--wav':
        if (i + 1 >= arguments.length) return _fail('$argument needs a value.');
        final value = arguments[++i];
        if (argument == '--device') {
          device = value;
        } else {
          wavDirectory = value;
        }
      default:
        final effect = SoundEffect.values
            .where((e) => e.name == argument)
            .firstOrNull;
        if (effect == null) return _fail('Unknown effect "$argument".');
        effects.add(effect);
    }
  }
  if (effects.isEmpty) effects.addAll(SoundEffect.values);

  if (wavDirectory != null) {
    _writeWavFiles(Directory(wavDirectory), effects);
  } else {
    _play(device, effects);
  }
}

void _play(String device, List<SoundEffect> effects) {
  final AlsaPlayback pcm;
  try {
    pcm = AlsaPlayback.open(device: device, sampleRate: kSoundSampleRate);
  } catch (error) {
    stderr.writeln(error);
    exitCode = 1;
    return;
  }
  stdout.writeln('Opened ALSA device "$device" at $kSoundSampleRate Hz.');
  final silence = Int16List(kSoundSampleRate * _pause.inMilliseconds ~/ 1000);
  try {
    for (final effect in effects) {
      final samples = _toPcm16(renderSoundEffect(effect));
      final written = pcm.write(samples);
      stdout.writeln(
        '${effect.name.padRight(10)} $written frames '
        '(${_milliseconds(written)} ms)',
      );
      // Streaming silence instead of sleeping keeps the device running and
      // makes every gap identical.
      pcm.write(silence);
    }
    pcm.drain();
  } catch (error) {
    stderr.writeln(error);
    exitCode = 1;
  } finally {
    pcm.close();
  }
}

void _writeWavFiles(Directory directory, List<SoundEffect> effects) {
  directory.createSync(recursive: true);
  for (final effect in effects) {
    final samples = _toPcm16(renderSoundEffect(effect));
    final file = File('${directory.path}/${effect.name}.wav')
      ..writeAsBytesSync(_wav(samples, kSoundSampleRate));
    stdout.writeln(
      '${file.path} ${samples.length} frames '
      '(${_milliseconds(samples.length)} ms)',
    );
  }
}

Int16List _toPcm16(Float32List samples) => Int16List.fromList([
  for (final sample in samples) (sample.clamp(-1, 1) * 32767).round(),
]);

/// Canonical 44-byte RIFF/WAVE header followed by little-endian samples.
Uint8List _wav(Int16List samples, int sampleRate) {
  const channels = 1;
  const bytesPerSample = 2;
  final dataBytes = samples.length * bytesPerSample;
  final header = ByteData(44)
    ..setUint32(0, 0x52494646) // "RIFF"
    ..setUint32(4, 36 + dataBytes, Endian.little)
    ..setUint32(8, 0x57415645) // "WAVE"
    ..setUint32(12, 0x666d7420) // "fmt "
    ..setUint32(16, 16, Endian.little) // PCM fmt chunk size
    ..setUint16(20, 1, Endian.little) // PCM format tag
    ..setUint16(22, channels, Endian.little)
    ..setUint32(24, sampleRate, Endian.little)
    ..setUint32(28, sampleRate * channels * bytesPerSample, Endian.little)
    ..setUint16(32, channels * bytesPerSample, Endian.little)
    ..setUint16(34, 16, Endian.little) // bits per sample
    ..setUint32(36, 0x64617461) // "data"
    ..setUint32(40, dataBytes, Endian.little);
  final data = ByteData(dataBytes);
  for (var i = 0; i < samples.length; i++) {
    data.setInt16(i * bytesPerSample, samples[i], Endian.little);
  }
  return (BytesBuilder(copy: false)
        ..add(header.buffer.asUint8List())
        ..add(data.buffer.asUint8List()))
      .takeBytes();
}

int _milliseconds(int frames) => frames * 1000 ~/ kSoundSampleRate;

void _printUsage(IOSink sink) {
  sink.writeln(_usage);
  for (final effect in SoundEffect.values) {
    sink.writeln('  ${effect.name}');
  }
}

void _fail(String message) {
  stderr.writeln(message);
  _printUsage(stderr);
  exitCode = 64;
}
