// Persistent state for passive update checks (e.g. every 24 hours):
// `$XDG_STATE_HOME/switch-launcher/update_check.json`.

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/domain/update_channel.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/storage/json_state_store.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

/// Persisted result of the last passive update check.
@immutable
final class UpdateCheckState {
  const UpdateCheckState({
    this.lastCheckedAt,
    this.availableVersion,
    this.availableTag,
    this.channel = UpdateChannel.stable,
  });

  static const empty = UpdateCheckState();

  /// Default passive check cadence.
  static const defaultInterval = Duration(hours: 24);

  final DateTime? lastCheckedAt;
  final String? availableVersion;
  final String? availableTag;

  /// Channel the check was made on: a result of another one says nothing.
  final UpdateChannel channel;

  /// Returns true when no check has ever completed or at least [interval] has
  /// elapsed since [lastCheckedAt].
  bool isDue(DateTime now, Duration interval) {
    final last = lastCheckedAt;
    if (last == null) return true;
    return now.toUtc().difference(last.toUtc()) >= interval;
  }

  @override
  bool operator ==(Object other) =>
      other is UpdateCheckState &&
      other.lastCheckedAt == lastCheckedAt &&
      other.availableVersion == availableVersion &&
      other.availableTag == availableTag &&
      other.channel == channel;

  @override
  int get hashCode =>
      Object.hash(lastCheckedAt, availableVersion, availableTag, channel);

  @override
  String toString() =>
      'UpdateCheckState(lastCheckedAt: $lastCheckedAt, '
      'availableVersion: $availableVersion, availableTag: $availableTag, '
      'channel: ${channel.name})';
}

/// Where passive update-check metadata is stored. A missing or damaged file
/// falls back to [UpdateCheckState.empty].
abstract interface class UpdateCheckStore {
  /// The store built by default. Tests may swap it for [MemoryUpdateCheckStore].
  static UpdateCheckStore Function() createDefault = FileUpdateCheckStore.new;

  Future<UpdateCheckState> load();

  /// Throws [StoreException].
  Future<void> save(UpdateCheckState state);
}

/// In-memory [UpdateCheckStore] for tests.
class MemoryUpdateCheckStore implements UpdateCheckStore {
  MemoryUpdateCheckStore([this.state = UpdateCheckState.empty]);

  UpdateCheckState state;

  @override
  Future<UpdateCheckState> load() async => state;

  @override
  Future<void> save(UpdateCheckState state) async => this.state = state;
}

/// `$XDG_STATE_HOME/switch-launcher/update_check.json` (or `<stateDir>/update_check.json`).
class FileUpdateCheckStore implements UpdateCheckStore {
  FileUpdateCheckStore({
    String? stateDir,
    String? path,
    Map<String, String>? environment,
  }) : _store = FileJsonStateStore(
         fileName: fileName,
         path: path ?? (stateDir != null ? p.join(stateDir, fileName) : null),
         environment: environment,
         fallback: UpdateCheckState.empty,
         decode: _decode,
         encode: _encode,
         logger: Log.app,
         label: 'update check',
       );

  static const fileName = 'update_check.json';

  final FileJsonStateStore<UpdateCheckState> _store;

  @visibleForTesting
  String get path => _store.path;

  static UpdateCheckState _decode(Object? raw) {
    if (raw is! Map) throw const FormatException('not an object');
    final rawAt = raw['lastCheckedAt'];
    final lastCheckedAt = rawAt is String ? DateTime.tryParse(rawAt) : null;
    final rawVersion = raw['availableVersion'];
    final availableVersion = rawVersion is String && rawVersion.isNotEmpty
        ? rawVersion
        : null;
    final rawTag = raw['availableTag'];
    final availableTag = rawTag is String && rawTag.isNotEmpty ? rawTag : null;
    return UpdateCheckState(
      lastCheckedAt: lastCheckedAt,
      availableVersion: availableVersion,
      availableTag: availableTag,
      channel:
          UpdateChannel.values.asNameMap()[raw['channel']] ??
          UpdateChannel.stable,
    );
  }

  static Object _encode(UpdateCheckState state) => {
    'version': 1,
    if (state.channel != UpdateChannel.stable) 'channel': state.channel.name,
    if (state.lastCheckedAt case final at?)
      'lastCheckedAt': at.toUtc().toIso8601String(),
    if (state.availableVersion case final version?) 'availableVersion': version,
    if (state.availableTag case final tag?) 'availableTag': tag,
  };

  @override
  Future<UpdateCheckState> load() => _store.read();

  /// Atomic: written aside, then renamed over the previous file.
  @override
  Future<void> save(UpdateCheckState state) => _store.write(state);
}
