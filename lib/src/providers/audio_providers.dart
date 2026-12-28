// Interface sounds, Riverpod-wrapped.
//
// This is the *only* place that knows which sound backends exist, mirroring
// `powerPortProvider`. [SoundEffects] depends on the `SoundOutputPort`
// contract; adding a target is one `<os>_sound_output.dart` next to the audio
// feature and one branch in [platformSoundOutput].
//
// The default instance is never started, so every provider graph built by the
// tests stays silent. The composition root (main.dart) overrides it with a
// started [SoundEffects] — it has to exist before the provider scope so the
// device opens while the rest of the backend boots.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:launcher_audio/launcher_audio.dart';
import 'package:switch_launcher/src/features/audio/application/sound_player.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

/// The sound backend of the running platform. Unknown platforms stay silent
/// and log why.
SoundOutputPort platformSoundOutput() {
  if (Platform.isLinux) return const LinuxSoundOutput();
  return const UnsupportedSoundOutput();
}

final soundOutputPortProvider = Provider<SoundOutputPort>(
  (_) => platformSoundOutput(),
);

final soundEffectsProvider = Provider<SoundEffects>((ref) {
  final sounds = SoundEffects(output: ref.watch(soundOutputPortProvider));
  ref.onDispose(() => unawaited(sounds.dispose()));
  return sounds;
});

/// Plays the startup chime once after bootstrap completes, respecting the
/// user's sound effects enabled and volume settings.
final startupSoundProvider = Provider<void>((ref) {
  final sound = ref.read(settingsProvider.select((s) => s.sound));
  ref.read(soundEffectsProvider)
    ..enabled = sound.effects
    ..volume = sound.volume
    ..play(SoundEffect.startup);
});
