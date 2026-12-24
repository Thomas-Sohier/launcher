// Play time per application: how long each one has actually run in front of
// the player. Its own file next to the launch history, which is capped and
// reordered: a total must outlive the 200 entries.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/shared/io/atomic_file.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/state_root.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

/// Where the totals are kept, by catalogue id. A missing or damaged file means
/// no time played: it must never keep the launcher from starting.
abstract interface class PlayTimeStore {
  /// The store the provider builds by default. `test/flutter_test_config.dart`
  /// swaps it for one in memory, so no test touches the real state folder.
  @visibleForTesting
  static PlayTimeStore Function() createDefault = FilePlayTimeStore.new;

  Future<Map<String, Duration>> read();

  /// Throws [StoreException].
  Future<void> write(Map<String, Duration> totals);
}

/// `$XDG_STATE_HOME/switch-launcher/play_time.json` (`~/.local/state/…` when
/// the variable is unset).
class FilePlayTimeStore implements PlayTimeStore {
  FilePlayTimeStore({String? path, Map<String, String>? environment})
    : path = path ?? _defaultPath(environment ?? Platform.environment);

  final String path;

  /// Beyond this a value is damage, not play.
  static const _absurd = Duration(days: 3650);

  static String _defaultPath(Map<String, String> env) =>
      p.join(launcherStateRoot(env), 'play_time.json');

  @override
  Future<Map<String, Duration>> read() async {
    try {
      final raw = jsonDecode(await File(path).readAsString());
      if (raw is! Map || raw['seconds'] is! Map) return const {};
      return {
        for (final MapEntry(:key, :value) in (raw['seconds'] as Map).entries)
          if (key is String &&
              key.isNotEmpty &&
              value is int &&
              value > 0 &&
              value <= _absurd.inSeconds)
            key: Duration(seconds: value),
      };
    } on FileSystemException {
      return const {};
    } on FormatException catch (e) {
      Log.catalog.warning('play time unreadable ($path)', e);
      return const {};
    }
  }

  /// Atomic: written aside, then renamed over the previous file.
  @override
  Future<void> write(Map<String, Duration> totals) async {
    try {
      await atomicWriteString(
        path,
        jsonEncode({
          'version': 1,
          'seconds': {
            for (final MapEntry(:key, :value) in totals.entries)
              key: value.inSeconds,
          },
        }),
      );
    } on FileSystemException catch (e) {
      throw StoreException('$path: $e');
    }
  }
}

/// Totals that last as long as the process.
class MemoryPlayTimeStore implements PlayTimeStore {
  MemoryPlayTimeStore([Map<String, Duration> totals = const {}])
    : totals = {...totals};

  Map<String, Duration> totals;

  @override
  Future<Map<String, Duration>> read() async => totals;

  @override
  Future<void> write(Map<String, Duration> totals) async =>
      this.totals = totals;
}

final playTimeStoreProvider = Provider<PlayTimeStore>(
  (_) => PlayTimeStore.createDefault(),
);

final playTimeProvider =
    AsyncNotifierProvider<PlayTimeNotifier, Map<String, Duration>>(
      PlayTimeNotifier.new,
    );

/// Counts the running application while it has the screen. Fed by the shell
/// from the lifecycle stream, like the launch history. Totals of applications
/// removed from the catalogue are kept, like their history.
class PlayTimeNotifier extends AsyncNotifier<Map<String, Duration>> {
  /// The most a sudden power cut can lose.
  static const checkpoint = Duration(minutes: 5);

  String? _counting;
  Duration _since = Duration.zero;
  Timer? _timer;

  /// The application was left behind the launcher and not yet returned to.
  bool _away = false;

  /// Additions and their writes, one at a time and in order.
  Future<void> _queue = Future.value();

  /// Latest totals, still readable once the notifier is disposed.
  Map<String, Duration>? _latest;

  @override
  Future<Map<String, Duration>> build() {
    _latest = null;
    ref.onDispose(() => _timer?.cancel());
    return ref.read(playTimeStoreProvider).read();
  }

  /// [menuOverApplication]: the Guide menu leaves the application running on
  /// screen (realtime stream) instead of covering it with the launcher.
  void observe(LifecycleSnapshot snapshot, {bool menuOverApplication = false}) {
    final String? id;
    switch (snapshot) {
      case FollowedSession(
            :final state,
            :final guideState,
            :final applicationId,
          )
          when !state.isTerminal:
        if (guideState == GuideSessionState.closed) {
          _away = false;
        } else if (guideState == GuideSessionState.retained ||
            (guideState == GuideSessionState.open && !menuOverApplication)) {
          _away = true;
        }
        id = state == LifecycleState.running && !_away ? applicationId : null;
      case NoSession() || PendingLaunch() || FollowedSession():
        _away = false;
        id = null;
    }
    if (id == _counting) return;
    unawaited(stop());
    if (id == null) return;
    _counting = id;
    _since = ref.read(monotonicClockProvider)();
    _timer = Timer.periodic(checkpoint, (_) => _commit());
  }

  /// Saves what is being counted and stops; completes once it is on disk.
  Future<void> stop() {
    _timer?.cancel();
    _timer = null;
    _commit();
    _counting = null;
    return _queue;
  }

  void _commit() {
    final id = _counting;
    if (id == null) return;
    final now = ref.read(monotonicClockProvider)();
    final played = now - _since;
    _since = now;
    if (played <= Duration.zero) return;
    // Read now: the time is saved even if the notifier goes meanwhile.
    final loaded = future;
    final store = ref.read(playTimeStoreProvider);
    _queue = _queue.then((_) => _add(id, played, loaded, store));
  }

  Future<void> _add(
    String id,
    Duration played,
    Future<Map<String, Duration>> loaded,
    PlayTimeStore store,
  ) async {
    final initial = await loaded;
    final previous = _latest ?? initial;
    final totals = Map<String, Duration>.unmodifiable({
      ...previous,
      id: (previous[id] ?? Duration.zero) + played,
    });
    _latest = totals;
    if (ref.mounted) state = AsyncData(totals);
    try {
      await store.write(totals);
    } on StoreException catch (e) {
      // Kept in memory; the next checkpoint writes the whole total again.
      Log.catalog.warning('play time not saved', e);
    }
  }
}
