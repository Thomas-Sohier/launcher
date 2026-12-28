// Stockage des profils de performance : `$XDG_STATE_HOME/switch-launcher/
// perf_profiles.json`, comme `history.json`, jamais le `config.toml`.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/storage/json_state_store.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

/// Un fichier absent ou abîmé donne des profils vides : il ne doit jamais
/// empêcher le démarrage.
abstract interface class PerfProfileStore {
  /// `test/flutter_test_config.dart` la remplace par un store en mémoire.
  static PerfProfileStore Function() createDefault = FilePerfProfileStore.new;

  Future<PerfProfiles> read();

  /// Lève [StoreException].
  Future<void> write(PerfProfiles profiles);
}

class FilePerfProfileStore implements PerfProfileStore {
  FilePerfProfileStore({String? path, Map<String, String>? environment})
    : _store = FileJsonStateStore(
        fileName: 'perf_profiles.json',
        path: path,
        environment: environment,
        fallback: PerfProfiles.empty,
        decode: _decode,
        encode: _encode,
        logger: Log.perf,
        label: 'perf profiles',
      );

  final FileJsonStateStore<PerfProfiles> _store;

  @visibleForTesting
  String get path => _store.path;

  static PerfProfiles _decode(Object? raw) {
    if (raw is! Map) throw const FormatException('not an object');
    final global = raw['global'];
    final apps = raw['apps'];
    return PerfProfiles(
      global: global is Map
          ? GamePerfProfile.fromJson(global)
          : GamePerfProfile.empty,
      apps: Map.unmodifiable({
        if (apps is Map)
          for (final e in apps.entries)
            if (e.key is String && e.value is Map)
              e.key as String: GamePerfProfile.fromJson(e.value as Map),
      }),
    );
  }

  static Object _encode(PerfProfiles profiles) => {
    'version': 2,
    'global': profiles.global.toJson(),
    'apps': {for (final e in profiles.apps.entries) e.key: e.value.toJson()},
  };

  @override
  Future<PerfProfiles> read() => _store.read();

  /// Atomique : écrit à côté, puis renommé par-dessus.
  @override
  Future<void> write(PerfProfiles profiles) => _store.write(profiles);
}

class MemoryPerfProfileStore implements PerfProfileStore {
  MemoryPerfProfileStore([this.profiles = PerfProfiles.empty]);

  PerfProfiles profiles;

  @override
  Future<PerfProfiles> read() async => profiles;

  @override
  Future<void> write(PerfProfiles profiles) async => this.profiles = profiles;
}
