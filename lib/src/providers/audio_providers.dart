// Interface sounds, Riverpod-wrapped.
//
// The default instance is never started, so every provider graph built by the
// tests stays silent. The composition root (main.dart) overrides it with a
// started [SoundEffects] backed by the ALSA worker isolate.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:switch_launcher/src/audio/sound_player.dart';

final soundEffectsProvider = Provider<SoundEffects>((ref) {
  final sounds = SoundEffects();
  ref.onDispose(() => unawaited(sounds.dispose()));
  return sounds;
});
