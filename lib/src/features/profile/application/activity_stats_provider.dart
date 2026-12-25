// Profile activity statistics: total play time, played games count, top games
// by play time, and most recent launches derived from play time, launch history
// and the current catalogue.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';

/// Activity summary for a single game or application.
@immutable
final class GameActivityEntry {
  const GameActivityEntry({
    required this.id,
    required this.title,
    required this.playTime,
    this.lastPlayedAt,
  });

  final String id;
  final String title;
  final Duration playTime;
  final DateTime? lastPlayedAt;

  @override
  bool operator ==(Object other) =>
      other is GameActivityEntry &&
      other.id == id &&
      other.title == title &&
      other.playTime == playTime &&
      other.lastPlayedAt == lastPlayedAt;

  @override
  int get hashCode => Object.hash(id, title, playTime, lastPlayedAt);

  @override
  String toString() =>
      'GameActivityEntry($id, $title, $playTime, $lastPlayedAt)';
}

/// Aggregated player activity shown in the Profile section.
@immutable
final class ActivityStats {
  const ActivityStats({
    required this.totalPlayTime,
    required this.playedGamesCount,
    this.topGames = const [],
    this.recentLaunches = const [],
  });

  static const empty = ActivityStats(
    totalPlayTime: Duration.zero,
    playedGamesCount: 0,
  );

  /// Minimum play time required for a game to appear in [topGames].
  static const minTopGamePlayTime = Duration(minutes: 1);

  /// Maximum number of entries kept in [topGames].
  static const maxTopGames = 5;

  /// Maximum number of entries kept in [recentLaunches].
  static const maxRecentLaunches = 5;

  final Duration totalPlayTime;
  final int playedGamesCount;
  final List<GameActivityEntry> topGames;
  final List<GameActivityEntry> recentLaunches;

  /// Number of focusable rows shown by the Activity statistics sub-page.
  int get displayRowCount => playedGamesCount == 0 && recentLaunches.isEmpty
      ? 0
      : 2 + topGames.length + recentLaunches.length;

  @override
  bool operator ==(Object other) =>
      other is ActivityStats &&
      other.totalPlayTime == totalPlayTime &&
      other.playedGamesCount == playedGamesCount &&
      listEquals(other.topGames, topGames) &&
      listEquals(other.recentLaunches, recentLaunches);

  @override
  int get hashCode => Object.hash(
    totalPlayTime,
    playedGamesCount,
    Object.hashAll(topGames),
    Object.hashAll(recentLaunches),
  );

  @override
  String toString() =>
      'ActivityStats($totalPlayTime, $playedGamesCount, '
      'top=${topGames.length}, recent=${recentLaunches.length})';
}

/// Pure aggregation used by [activityStatsProvider].
ActivityStats computeActivityStats({
  required Map<String, Duration> playTimes,
  required List<LaunchRecord> launchHistory,
  required Map<String, String> catalogTitles,
}) {
  final historyById = <String, LaunchRecord>{
    for (final record in launchHistory) record.id: record,
  };

  String resolveTitle(String id) {
    final catalogTitle = catalogTitles[id];
    if (catalogTitle != null && catalogTitle.isNotEmpty) return catalogTitle;
    final historyTitle = historyById[id]?.title;
    if (historyTitle != null && historyTitle.isNotEmpty) return historyTitle;
    return id;
  }

  var totalPlayTime = Duration.zero;
  final playedIds = <String>{for (final record in launchHistory) record.id};
  final topCandidates = <GameActivityEntry>[];

  for (final MapEntry(key: id, value: duration) in playTimes.entries) {
    if (duration <= Duration.zero) continue;
    totalPlayTime += duration;
    playedIds.add(id);
    if (duration >= ActivityStats.minTopGamePlayTime) {
      topCandidates.add(
        GameActivityEntry(
          id: id,
          title: resolveTitle(id),
          playTime: duration,
          lastPlayedAt: historyById[id]?.at,
        ),
      );
    }
  }

  topCandidates.sort((a, b) {
    final byPlayTime = b.playTime.compareTo(a.playTime);
    if (byPlayTime != 0) return byPlayTime;
    final aAt = a.lastPlayedAt;
    final bAt = b.lastPlayedAt;
    if (aAt != null && bAt != null) {
      final byRecent = bAt.compareTo(aAt);
      if (byRecent != 0) return byRecent;
    } else if (bAt != null) {
      return 1;
    } else if (aAt != null) {
      return -1;
    }
    return a.id.compareTo(b.id);
  });

  final topGames = List<GameActivityEntry>.unmodifiable(
    topCandidates.take(ActivityStats.maxTopGames),
  );

  final recentLaunches = List<GameActivityEntry>.unmodifiable([
    for (final record in launchHistory.take(ActivityStats.maxRecentLaunches))
      GameActivityEntry(
        id: record.id,
        title: resolveTitle(record.id),
        playTime: playTimes[record.id] ?? Duration.zero,
        lastPlayedAt: record.at,
      ),
  ]);

  return ActivityStats(
    totalPlayTime: totalPlayTime,
    playedGamesCount: playedIds.length,
    topGames: topGames,
    recentLaunches: recentLaunches,
  );
}

/// Live profile activity statistics combining play time, launch history, and
/// catalogue title resolution.
final activityStatsProvider = Provider.autoDispose<ActivityStats>((ref) {
  final playTimes =
      ref.watch(playTimeProvider).value ?? const <String, Duration>{};
  final launchHistory =
      ref.watch(launchHistoryProvider).value ?? const <LaunchRecord>[];
  final applications = ref.watch(catalogApplicationsProvider);
  final catalogTitles = <String, String>{
    for (final app in applications) app.id: app.title,
  };
  return computeActivityStats(
    playTimes: playTimes,
    launchHistory: launchHistory,
    catalogTitles: catalogTitles,
  );
});
