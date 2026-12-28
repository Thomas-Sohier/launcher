// Persistent per-output-kind audio volume memory:
// `$XDG_STATE_HOME/switch-launcher/audio_route_volumes.json`.

import 'package:launcher_audio/launcher_audio.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/storage/json_state_store.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

/// Maps [AudioRouteKind.name] to a saved volume fraction (`0.0..1.0`).
/// A missing or damaged file means no saved per-output volumes.
abstract interface class AudioRouteVolumeStore {
  /// Replaced by an in-memory store in `test/flutter_test_config.dart`.
  static AudioRouteVolumeStore Function() createDefault =
      FileAudioRouteVolumeStore.new;

  Future<Map<String, double>> read();

  /// Throws [StoreException].
  Future<void> write(Map<String, double> volumes);
}

class FileAudioRouteVolumeStore implements AudioRouteVolumeStore {
  FileAudioRouteVolumeStore({String? path, Map<String, String>? environment})
    : _store = FileJsonStateStore(
        fileName: 'audio_route_volumes.json',
        path: path,
        environment: environment,
        fallback: const {},
        decode: _decode,
        encode: _encode,
        logger: Log.audio,
        label: 'audio route volumes',
      );

  final FileJsonStateStore<Map<String, double>> _store;

  static final _knownKinds = {
    for (final kind in AudioRouteKind.values) kind.name,
  };

  static Map<String, double> _decode(Object? raw) {
    if (raw is! Map) throw const FormatException('not an object');
    final rawVolumes = raw['volumes'];
    if (rawVolumes == null) return const {};
    if (rawVolumes is! Map) throw const FormatException('volumes not a map');
    return Map.unmodifiable({
      for (final MapEntry(:key, :value) in rawVolumes.entries)
        if (key is String &&
            _knownKinds.contains(key) &&
            value is num &&
            value.isFinite)
          key: value.toDouble().clamp(0.0, 1.0),
    });
  }

  static Object _encode(Map<String, double> volumes) => {
    'version': 1,
    'volumes': {
      for (final MapEntry(:key, :value) in volumes.entries)
        if (_knownKinds.contains(key) && value.isFinite)
          key: value.clamp(0.0, 1.0),
    },
  };

  @override
  Future<Map<String, double>> read() => _store.read();

  /// Atomic: written beside, then renamed over.
  @override
  Future<void> write(Map<String, double> volumes) => _store.write(volumes);
}

class MemoryAudioRouteVolumeStore implements AudioRouteVolumeStore {
  MemoryAudioRouteVolumeStore([Map<String, double> volumes = const {}])
    : volumes = Map.of(volumes);

  Map<String, double> volumes;

  @override
  Future<Map<String, double>> read() async => Map.unmodifiable(volumes);

  @override
  Future<void> write(Map<String, double> volumes) async =>
      this.volumes = Map.of(volumes);
}
