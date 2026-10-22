// Launch history: the catalogue ids of the applications started, most recent
// first. It orders the home rows like the console's "last played", and is
// machine state rather than configuration: it lives in its own JSON file
// under `$XDG_STATE_HOME`, never in the hand-edited `config.toml`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';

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

  Future<List<String>> read();

  Future<void> write(List<String> recent);
}

/// `$XDG_STATE_HOME/switch-launcher/history.json` (`~/.local/state/…` when
/// the variable is unset).
class FileLaunchHistoryStore implements LaunchHistoryStore {
  FileLaunchHistoryStore({String? path, Map<String, String>? environment})
    : path = path ?? _defaultPath(environment ?? Platform.environment);

  final String path;

  static String _defaultPath(Map<String, String> env) {
    final home = env['HOME'] ?? Directory.current.path;
    final state = env['XDG_STATE_HOME'];
    final base = state != null && state.isNotEmpty
        ? state
        : '$home/.local/state';
    return '$base/switch-launcher/history.json';
  }

  @override
  Future<List<String>> read() async {
    try {
      final raw = jsonDecode(await File(path).readAsString());
      if (raw is! Map || raw['recent'] is! List) return const [];
      return List.unmodifiable(
        (raw['recent'] as List).whereType<String>().toSet(),
      );
    } on FileSystemException {
      return const [];
    } on FormatException {
      return const [];
    }
  }

  /// Atomic: written aside, then renamed over the previous file.
  @override
  Future<void> write(List<String> recent) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final partial = File('$path.part');
    await partial.writeAsString(
      jsonEncode({'version': 1, 'recent': recent}),
      flush: true,
    );
    await partial.rename(path);
  }
}

/// A history that lasts as long as the process.
class MemoryLaunchHistoryStore implements LaunchHistoryStore {
  MemoryLaunchHistoryStore([this.recent = const []]);

  List<String> recent;

  @override
  Future<List<String>> read() async => recent;

  @override
  Future<void> write(List<String> recent) async => this.recent = recent;
}

final launchHistoryStoreProvider = Provider<LaunchHistoryStore>(
  (_) => LaunchHistoryStore.createDefault(),
);

final launchHistoryProvider =
    AsyncNotifierProvider<LaunchHistoryNotifier, List<String>>(
      LaunchHistoryNotifier.new,
    );

/// The history, most recent first. An application counts as launched once
/// its window is up (`running`): a launch that fails or times out leaves the
/// order alone, and resuming a paused session is not a new launch.
///
/// The shell feeds [observe] from the lifecycle controller's own stream: a
/// provider subscription would pause whenever no widget watches the home.
class LaunchHistoryNotifier extends AsyncNotifier<List<String>> {
  /// Id of the run already recorded, so the pause/resume round trips of one
  /// session record it once.
  String? _recordedRun;

  @override
  Future<List<String>> build() => ref.read(launchHistoryStoreProvider).read();

  void observe(LifecycleSnapshot snapshot) {
    if (snapshot.state.isTerminal) {
      _recordedRun = null;
      return;
    }
    final id = snapshot.applicationId;
    if (snapshot.state != LifecycleState.running || id == _recordedRun) {
      return;
    }
    _recordedRun = id;
    record(id);
  }

  /// Moves [id] to the front of the history and saves it.
  Future<void> record(String id) async {
    final previous = await future;
    final recent = List<String>.unmodifiable(
      [
        id,
        ...previous.where((known) => known != id),
      ].take(LaunchHistoryStore.maxEntries),
    );
    state = AsyncData(recent);
    try {
      await ref.read(launchHistoryStoreProvider).write(recent);
    } on FileSystemException {
      // The order still holds for this run; the next launch tries again.
    }
  }
}
