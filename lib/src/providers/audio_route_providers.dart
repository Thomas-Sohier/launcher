// Audio output route switching, Riverpod-wrapped.
//
// The only place that selects a platform backend for [AudioRoutePort].

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/audio/application/audio_route_port.dart';
import 'package:switch_launcher/src/features/audio/application/linux_audio_route.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

AudioRoutePort platformAudioRoute() {
  if (Platform.isLinux) return LinuxAudioRoute();
  return const UnsupportedAudioRoute();
}

/// Factory of the default backend; swapped by `test/flutter_test_config.dart`.
AudioRoutePort Function() createAudioRoutePort = platformAudioRoute;

final audioRoutePortProvider = Provider<AudioRoutePort>(
  (_) => createAudioRoutePort(),
);

final audioRoutesProvider =
    NotifierProvider<AudioRoutesNotifier, List<AudioRoute>>(
      AudioRoutesNotifier.new,
    );

class AudioRoutesNotifier extends Notifier<List<AudioRoute>> {
  @override
  List<AudioRoute> build() => const [];

  AudioRoutePort get _port => ref.read(audioRoutePortProvider);

  Future<void> refresh() async {
    final routes = await _port.listRoutes();
    if (!ref.mounted) return;
    state = routes;
  }

  /// Directly selects the audio output route with [id].
  /// Returns true on success, or false if the backend fails.
  Future<bool> setRoute(String id) async {
    try {
      await _port.setDefault(id);
      await refresh();
      return true;
    } on AudioRouteException catch (e) {
      Log.audio.warning('audio route switch failed for $id', e);
      return false;
    }
  }

  /// Cycles to the next or previous audio output route.
  /// Throws [AudioRouteException] on failure.
  Future<void> step(int direction) async {
    final routes = state;
    if (routes.length < 2) return;
    final currentIndex = routes.indexWhere((r) => r.isDefault);
    final start = currentIndex < 0 ? 0 : currentIndex;
    final nextIndex = (start + direction + routes.length) % routes.length;
    final target = routes[nextIndex];
    state = List.unmodifiable([
      for (final route in routes)
        AudioRoute(
          id: route.id,
          name: route.name,
          isDefault: route.id == target.id,
        ),
    ]);
    try {
      await _port.setDefault(target.id);
      await refresh();
    } on AudioRouteException {
      try {
        await refresh();
      } on Object catch (e) {
        Log.audio.warning('audio route refresh after failure failed', e);
      }
      rethrow;
    }
  }
}
