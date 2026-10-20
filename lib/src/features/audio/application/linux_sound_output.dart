import 'dart:typed_data';

import 'package:launcher_linux_ffi/alsa.dart';
import 'package:switch_launcher/src/features/audio/application/sound_output_port.dart';

/// ALSA playback through libasound. [AlsaException] and the bindings'
/// [UnsupportedError] never leave this file: they arrive as
/// [SoundOutputException].
class LinuxSoundOutput implements SoundOutputPort {
  const LinuxSoundOutput();

  @override
  SoundOutput open({
    required String device,
    required int sampleRate,
    required Duration latency,
  }) => _AlsaSoundOutput(
    _translated(
      () => AlsaPlayback.open(
        device: device,
        sampleRate: sampleRate,
        latency: latency,
      ),
    ),
  );
}

class _AlsaSoundOutput implements SoundOutput {
  _AlsaSoundOutput(this._pcm);

  final AlsaPlayback _pcm;

  @override
  void write(Int16List samples) => _translated(() => _pcm.write(samples));

  @override
  void drop() => _translated(_pcm.drop);

  @override
  void close() => _translated(_pcm.close);
}

T _translated<T>(T Function() call) {
  try {
    return call();
  } on AlsaException catch (error) {
    final device = error.device == null ? '' : ' (device "${error.device}")';
    throw SoundOutputException('${error.message}$device');
  } on UnsupportedError catch (error) {
    throw SoundOutputException('${error.message ?? error}');
  }
}
