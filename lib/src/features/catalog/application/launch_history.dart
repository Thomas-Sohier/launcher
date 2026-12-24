// Launch history: what the launcher started, most recent first. It orders the
// home rows like the console's "last played" and tells how long ago the last
// one was — machine state rather than configuration: it lives in its own JSON
// file under `$XDG_STATE_HOME`, never in the hand-edited `config.toml`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/io/atomic_file.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/state_root.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

/// One launch: the catalogue id, the title shown on its tile (kept so a tile
/// removed from the catalogue still has a name), and when its window came up.
///
/// [at] is null for entries written by a launcher that did not record time
/// (state file version 1): the order still holds, the caption goes without.
@immutable
class LaunchRecord {
  const LaunchRecord(this.id, {this.title, this.at});

  final String id;
  final String? title;
  final DateTime? at;

  @override
  bool operator ==(Object other) =>
      other is LaunchRecord &&
      other.id == id &&
      other.title == title &&
      other.at == at;

  @override
  int get hashCode => Object.hash(id, title, at);

  @override
  String toString() => 'LaunchRecord($id, $title, $at)';
}

/// Where the history is kept. A missing or damaged history is an empty one:
/// losing the order must never keep the launcher from starting.
abstract interface class LaunchHistoryStore {
  /// Ids of applications removed from the catalogue stay until pushed out by
  /// newer launches.
  static const maxEntries = 200;

  /// The store the provider builds by default. `test/flutter_test_config.dart`
  /// swaps it for one in memory, so no test reads or writes the real state
  /// folder.
  @visibleForTesting
  static LaunchHistoryStore Function() createDefault =
      FileLaunchHistoryStore.new;

  Future<List<LaunchRecord>> read();

  /// Throws [StoreException].
  Future<void> write(List<LaunchRecord> recent);
}

/// `$XDG_STATE_HOME/switch-launcher/history.json` (`~/.local/state/…` when
/// the variable is unset).
class FileLaunchHistoryStore implements LaunchHistoryStore {
  FileLaunchHistoryStore({String? path, Map<String, String>? environment})
    : path = path ?? _defaultPath(environment ?? Platform.environment);

  final String path;

  static String _defaultPath(Map<String, String> env) =>
      p.join(launcherStateRoot(env), 'history.json');

  @override
  Future<List<LaunchRecord>> read() async {
    try {
      final raw = jsonDecode(await File(path).readAsString());
      if (raw is! Map || raw['recent'] is! List) return const [];
      final records = <LaunchRecord>[];
      final seen = <String>{};
      for (final entry in raw['recent'] as List) {
        final record = _record(entry);
        // A version 1 file holds bare ids: the order is all it knows.
        if (record == null || !seen.add(record.id)) continue;
        records.add(record);
      }
      return List.unmodifiable(records);
    } on FileSystemException {
      return const [];
    } on FormatException catch (e) {
      Log.catalog.warning('launch history unreadable ($path)', e);
      return const [];
    }
  }

  static LaunchRecord? _record(Object? entry) {
    if (entry case final String id when id.isNotEmpty) {
      return LaunchRecord(id);
    }
    if (entry is! Map) return null;
    final id = entry['id'];
    if (id is! String || id.isEmpty) return null;
    final title = entry['title'];
    final at = entry['at'];
    return LaunchRecord(
      id,
      title: title is String && title.isNotEmpty ? title : null,
      at: at is String ? DateTime.tryParse(at) : null,
    );
  }

  /// Atomic: written aside, then renamed over the previous file.
  @override
  Future<void> write(List<LaunchRecord> recent) async {
    try {
      await atomicWriteString(
        path,
        jsonEncode({
          'version': 2,
          'recent': [
            for (final record in recent)
              {
                'id': record.id,
                if (record.title case final title?) 'title': title,
                if (record.at case final at?)
                  'at': at.toUtc().toIso8601String(),
              },
          ],
        }),
      );
    } on FileSystemException catch (e) {
      throw StoreException('$path: $e');
    }
  }
}

/// A history that lasts as long as the process.
class MemoryLaunchHistoryStore implements LaunchHistoryStore {
  /// [ids] seed an untimed history, as a version 1 file would.
  MemoryLaunchHistoryStore([List<String> ids = const []])
    : recent = [for (final id in ids) LaunchRecord(id)];

  /// A history of records, times included: fixtures and the tests that check
  /// the "last launched" caption.
  MemoryLaunchHistoryStore.records(List<LaunchRecord> recent)
    : recent = [...recent];

  List<LaunchRecord> recent;

  /// The ids in order: what the tests that only care about the ranking read.
  List<String> get ids => [for (final record in recent) record.id];

  @override
  Future<List<LaunchRecord>> read() async => recent;

  @override
  Future<void> write(List<LaunchRecord> recent) async => this.recent = recent;
}

final launchHistoryStoreProvider = Provider<LaunchHistoryStore>(
  (_) => LaunchHistoryStore.createDefault(),
);

final launchHistoryProvider =
    AsyncNotifierProvider<LaunchHistoryNotifier, List<LaunchRecord>>(
      LaunchHistoryNotifier.new,
    );

/// The ids of the history, most recent first: what orders the home rows.
/// A [ValueList]: a history change that keeps the order notifies nobody.
final launchOrderProvider = Provider<List<String>>(
  (ref) => ValueList([
    for (final record
        in ref.watch(launchHistoryProvider).value ?? const <LaunchRecord>[])
      record.id,
  ]),
);

/// The latest launch, for the line the home shows in the empty band under the
/// row. Null until something has been launched.
final lastLaunchProvider = Provider<LaunchRecord?>((ref) {
  final history =
      ref.watch(launchHistoryProvider).value ?? const <LaunchRecord>[];
  return history.isEmpty ? null : history.first;
});

/// The history, most recent first. An application counts as launched once
/// its window is up (`running`): a launch that fails or times out leaves the
/// order alone, and resuming a paused session is not a new launch.
///
/// The shell feeds [observe] from the lifecycle controller's own stream: a
/// provider subscription would pause whenever no widget watches the home.
class LaunchHistoryNotifier extends AsyncNotifier<List<LaunchRecord>> {
  /// Id of the run already recorded, so the pause/resume round trips of one
  /// session record it once.
  String? _recordedRun;

  @override
  Future<List<LaunchRecord>> build() =>
      ref.read(launchHistoryStoreProvider).read();

  void observe(LifecycleSnapshot snapshot) {
    switch (snapshot) {
      case NoSession() || PendingLaunch():
        _recordedRun = null;
      case FollowedSession(:final state) when state.isTerminal:
        _recordedRun = null;
      case FollowedSession(:final state, :final applicationId, :final title):
        if (state != LifecycleState.running || applicationId == _recordedRun) {
          return;
        }
        _recordedRun = applicationId;
        record(applicationId, title: title);
    }
  }

  /// Moves [id] to the front of the history and saves it.
  Future<void> record(String id, {String? title}) async {
    // Read before the await: the launch is saved even if the notifier goes.
    final clock = ref.read(clockProvider);
    final store = ref.read(launchHistoryStoreProvider);
    final previous = await future;
    final recent = List<LaunchRecord>.unmodifiable(
      [
        LaunchRecord(id, title: title, at: clock()),
        ...previous.where((known) => known.id != id),
      ].take(LaunchHistoryStore.maxEntries),
    );
    if (ref.mounted) state = AsyncData(recent);
    try {
      await store.write(recent);
    } on StoreException catch (e) {
      // The order still holds for this run; the next launch tries again.
      Log.catalog.warning('launch history not saved', e);
    }
  }
}
