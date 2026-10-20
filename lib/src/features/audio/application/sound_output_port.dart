import 'dart:typed_data';

/// Where interface sounds are played.
///
/// [open] runs on the audio worker isolate, so implementations travel through
/// `Isolate.spawn`: keep them free of native handles and open resources until
/// [open] is called.
abstract interface class SoundOutputPort {
  /// Opens a blocking mono stream of signed 16-bit samples at [sampleRate].
  ///
  /// [device] names the output in the backend's own vocabulary, `default`
  /// being the system default. [latency] bounds how far ahead of the speaker
  /// [SoundOutput.write] may queue. Throws [SoundOutputException].
  SoundOutput open({
    required String device,
    required int sampleRate,
    required Duration latency,
  });
}

/// An open output stream. Every call may throw [SoundOutputException].
abstract interface class SoundOutput {
  /// Queues [samples], blocking while the output buffer is full.
  void write(Int16List samples);

  /// Discards queued samples; the next [write] restarts the stream.
  void drop();

  void close();
}

/// The output could not be opened or stopped accepting samples.
class SoundOutputException implements Exception {
  const SoundOutputException(this.message);

  final String message;

  @override
  String toString() => 'SoundOutputException: $message';
}

/// Fallback for platforms without a sound backend: opening always fails, so
/// interface sounds stay silent and the reason is logged.
class UnsupportedSoundOutput implements SoundOutputPort {
  const UnsupportedSoundOutput();

  @override
  SoundOutput open({
    required String device,
    required int sampleRate,
    required Duration latency,
  }) => throw const SoundOutputException(
    'Sound effects are not supported on this platform.',
  );
}
