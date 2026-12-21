// Stockage des profils de performance : `$XDG_STATE_HOME/switch-launcher/
// perf_profiles.json`, comme `history.json`, jamais le `config.toml`.

import 'dart:convert';
import 'dart:io';

import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';

/// Un fichier absent ou abîmé donne des profils vides : il ne doit jamais
/// empêcher le démarrage.
abstract interface class PerfProfileStore {
  /// `test/flutter_test_config.dart` la remplace par un store en mémoire.
  static PerfProfileStore Function() createDefault = FilePerfProfileStore.new;

  Future<PerfProfiles> read();
  Future<void> write(PerfProfiles profiles);
}

class FilePerfProfileStore implements PerfProfileStore {
  FilePerfProfileStore({String? path, Map<String, String>? environment})
    : path = path ?? _defaultPath(environment ?? Platform.environment);

  final String path;

  static String _defaultPath(Map<String, String> env) {
    final home = env['HOME'] ?? Directory.current.path;
    final state = env['XDG_STATE_HOME'];
    final base = state != null && state.isNotEmpty
        ? state
        : '$home/.local/state';
    return '$base/switch-launcher/perf_profiles.json';
  }

  @override
  Future<PerfProfiles> read() async {
    try {
      final raw = jsonDecode(await File(path).readAsString());
      if (raw is! Map) return PerfProfiles.empty;
      final global = raw['global'];
      final apps = raw['apps'];
      return PerfProfiles(
        global: global is Map
            ? GamePerfProfile.fromJson(global)
            : GamePerfProfile.empty,
        apps: {
          if (apps is Map)
            for (final e in apps.entries)
              if (e.key is String && e.value is Map)
                e.key as String: GamePerfProfile.fromJson(e.value as Map),
        },
      );
    } on FileSystemException {
      return PerfProfiles.empty;
    } on FormatException {
      return PerfProfiles.empty;
    }
  }

  /// Atomique : écrit à côté, puis renommé par-dessus.
  @override
  Future<void> write(PerfProfiles profiles) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final partial = File('$path.part');
    await partial.writeAsString(
      jsonEncode({
        'version': 1,
        'global': profiles.global.toJson(),
        'apps': {
          for (final e in profiles.apps.entries) e.key: e.value.toJson(),
        },
      }),
      flush: true,
    );
    await partial.rename(path);
  }
}

class MemoryPerfProfileStore implements PerfProfileStore {
  MemoryPerfProfileStore([this.profiles = PerfProfiles.empty]);

  PerfProfiles profiles;

  @override
  Future<PerfProfiles> read() async => profiles;

  @override
  Future<void> write(PerfProfiles profiles) async => this.profiles = profiles;
}
