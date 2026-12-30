// Local cache of fetched game metadata (`game_metadata.json`), keyed by
// catalogue node id. Never blocks startup: a missing or damaged file simply
// means no extra metadata yet.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/artwork_search/models/game_metadata.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/storage/json_state_store.dart';

abstract interface class GameMetadataStore {
  @visibleForTesting
  static GameMetadataStore Function() createDefault = FileGameMetadataStore.new;

  Future<Map<String, GameMetadata>> read();
  Future<void> write(Map<String, GameMetadata> metadata);
}

class FileGameMetadataStore implements GameMetadataStore {
  FileGameMetadataStore({String? path, Map<String, String>? environment})
    : _store = FileJsonStateStore(
        fileName: 'game_metadata.json',
        path: path,
        environment: environment,
        fallback: const {},
        decode: _decode,
        encode: _encode,
        logger: Log.catalog,
        label: 'game metadata',
      );

  final FileJsonStateStore<Map<String, GameMetadata>> _store;

  @visibleForTesting
  String get path => _store.path;

  static Map<String, GameMetadata> _decode(Object? raw) {
    if (raw is! Map || raw['games'] is! Map) return const {};
    final out = <String, GameMetadata>{};
    for (final MapEntry(:key, :value) in (raw['games'] as Map).entries) {
      if (key is! String || key.isEmpty) continue;
      final parsed = GameMetadata.fromJson(value);
      if (parsed != null) out[key] = parsed;
    }
    return Map.unmodifiable(out);
  }

  static Object _encode(Map<String, GameMetadata> metadata) => {
    'version': 1,
    'games': {
      for (final MapEntry(:key, :value) in metadata.entries)
        key: value.toJson(),
    },
  };

  @override
  Future<Map<String, GameMetadata>> read() => _store.read();

  @override
  Future<void> write(Map<String, GameMetadata> metadata) =>
      _store.write(metadata);
}

class MemoryGameMetadataStore implements GameMetadataStore {
  MemoryGameMetadataStore([Map<String, GameMetadata> initial = const {}])
    : _data = {...initial};

  Map<String, GameMetadata> _data;

  @override
  Future<Map<String, GameMetadata>> read() async => Map.unmodifiable(_data);

  @override
  Future<void> write(Map<String, GameMetadata> metadata) async =>
      _data = {...metadata};
}

final gameMetadataStoreProvider = Provider<GameMetadataStore>(
  (_) => GameMetadataStore.createDefault(),
);

final gameMetadataProvider =
    AsyncNotifierProvider<GameMetadataNotifier, Map<String, GameMetadata>>(
      GameMetadataNotifier.new,
    );

class GameMetadataNotifier extends AsyncNotifier<Map<String, GameMetadata>> {
  @override
  Future<Map<String, GameMetadata>> build() =>
      ref.watch(gameMetadataStoreProvider).read();

  Future<void> put(String catalogId, GameMetadata metadata) async {
    final current = state.value ?? await future;
    final next = Map<String, GameMetadata>.unmodifiable({
      ...current,
      catalogId: metadata,
    });
    state = AsyncData(next);
    try {
      await ref.read(gameMetadataStoreProvider).write(next);
    } catch (error) {
      Log.catalog.warning('could not save game metadata: $error');
    }
  }

  Future<void> remove(String catalogId) async {
    final current = state.value ?? await future;
    if (!current.containsKey(catalogId)) return;
    final copy = Map<String, GameMetadata>.from(current)..remove(catalogId);
    final next = Map<String, GameMetadata>.unmodifiable(copy);
    state = AsyncData(next);
    try {
      await ref.read(gameMetadataStoreProvider).write(next);
    } catch (error) {
      Log.catalog.warning('could not save game metadata: $error');
    }
  }
}
