// Audio output route switching, Riverpod-wrapped.
//
// The only place that selects a platform backend for [AudioRoutePort].

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_audio/launcher_audio.dart';
import 'package:switch_launcher/src/features/audio/application/audio_route_volume_store.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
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

final audioRouteVolumeStoreProvider = Provider<AudioRouteVolumeStore>(
  (_) => AudioRouteVolumeStore.createDefault(),
);

final audioRoutesProvider =
    NotifierProvider<AudioRoutesNotifier, List<AudioRoute>>(
      AudioRoutesNotifier.new,
    );

class AudioRoutesNotifier extends Notifier<List<AudioRoute>> {
  AudioRouteKind? _lastDefaultKind;

  @override
  List<AudioRoute> build() => const [];

  AudioRoutePort get _port => ref.read(audioRoutePortProvider);

  static AudioRouteKind? _defaultKind(List<AudioRoute> routes) =>
      routes.where((r) => r.isDefault).firstOrNull?.kind;

  Future<void> refresh() async {
    final routes = await _port.listRoutes();
    if (!ref.mounted) return;
    final previousKind = _lastDefaultKind;
    final nextKind = _defaultKind(routes);
    _lastDefaultKind = nextKind;
    state = routes;
    if (previousKind != null && nextKind != null && nextKind != previousKind) {
      await _restoreVolumeFor(nextKind);
    }
  }

  Future<void> _restoreVolumeFor(AudioRouteKind kind) async {
    final volumes = await ref.read(audioRouteVolumeStoreProvider).read();
    final saved = volumes[kind.name];
    if (!ref.mounted || saved == null) return;
    try {
      if (ref.exists(quickLevelsKeeperProvider)) {
        ref.read(quickLevelsKeeperProvider).markVolumeTouched();
      }
      await ref.read(quickSettingsPortProvider).setVolume(saved);
      Log.audio.info(
        'restored volume ${(saved * 100).round()}% for ${kind.name}',
      );
    } on Object catch (e) {
      Log.audio.warning('volume not restored for ${kind.name}', e);
    }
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
        route.copyWith(isDefault: route.id == target.id),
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
