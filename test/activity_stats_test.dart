import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/profile/application/activity_stats_provider.dart';

CatalogApplication _app(String id, String title) => CatalogApplicationAdapter(
  namespace: 'steam',
  sourceId: id,
  source: const CatalogSource(kind: CatalogSourceKind.steam),
  title: title,
  launchSpec: ApplicationLaunchSpec(executable: id),
);

void main() {
  group('ActivityStats models', () {
    test('GameActivityEntry and ActivityStats implement value equality', () {
      final t1 = DateTime.utc(2026, 12, 20, 18, 30);
      final e1 = GameActivityEntry(
        id: 'steam:1',
        title: 'Hades',
        playTime: const Duration(hours: 12),
        lastPlayedAt: t1,
      );
      final e2 = GameActivityEntry(
        id: 'steam:1',
        title: 'Hades',
        playTime: const Duration(hours: 12),
        lastPlayedAt: t1,
      );
      final e3 = GameActivityEntry(
        id: 'steam:2',
        title: 'Celeste',
        playTime: const Duration(hours: 3),
        lastPlayedAt: t1,
      );

      expect(e1, e2);
      expect(e1.hashCode, e2.hashCode);
      expect(e1, isNot(e3));

      final s1 = ActivityStats(
        totalPlayTime: const Duration(hours: 15),
        playedGamesCount: 2,
        topGames: [e1, e3],
        recentLaunches: [e3, e1],
      );
      final s2 = ActivityStats(
        totalPlayTime: const Duration(hours: 15),
        playedGamesCount: 2,
        topGames: [e2, e3],
        recentLaunches: [e3, e2],
      );
      final s3 = ActivityStats(
        totalPlayTime: const Duration(hours: 15),
        playedGamesCount: 2,
        topGames: [e3, e1],
        recentLaunches: [e3, e1],
      );

      expect(s1, s2);
      expect(s1.hashCode, s2.hashCode);
      expect(s1, isNot(s3));
    });
  });

  group('activityStatsProvider', () {
    test(
      'returns empty stats when no play time or launch history exists',
      () async {
        final container = ProviderContainer(
          overrides: [
            playTimeStoreProvider.overrideWithValue(MemoryPlayTimeStore()),
            launchHistoryStoreProvider.overrideWithValue(
              MemoryLaunchHistoryStore(),
            ),
            catalogApplicationsProvider.overrideWithValue(const []),
          ],
        );
        addTearDown(container.dispose);

        await container.read(playTimeProvider.future);
        await container.read(launchHistoryProvider.future);

        expect(container.read(activityStatsProvider), ActivityStats.empty);
      },
    );

    test(
      'computes total play time, played games count, top 5 and recent 5',
      () async {
        final t1 = DateTime.utc(2026, 12, 25, 10);
        final t2 = DateTime.utc(2026, 12, 24, 10);
        final t3 = DateTime.utc(2026, 12, 23, 10);
        final t4 = DateTime.utc(2026, 12, 22, 10);
        final t5 = DateTime.utc(2026, 12, 21, 10);
        final t6 = DateTime.utc(2026, 12, 20, 10);

        final playTimeStore = MemoryPlayTimeStore({
          'steam:1': const Duration(hours: 10),
          'steam:2': const Duration(hours: 25),
          'steam:3': const Duration(hours: 5),
          'steam:4': const Duration(minutes: 90),
          'steam:5': const Duration(minutes: 1), // exactly at 1 min threshold
          'steam:6': const Duration(seconds: 59), // below 1 min threshold
          'steam:7': const Duration(hours: 2),
          'steam:zero': Duration.zero,
        });
        final historyStore = MemoryLaunchHistoryStore.records([
          LaunchRecord('steam:6', title: 'Short Game', at: t1),
          LaunchRecord('steam:1', title: 'Old Hades Title', at: t2),
          LaunchRecord('steam:8', title: 'No PlayTime Yet', at: t3),
          LaunchRecord('steam:2', title: 'Elden Ring', at: t4),
          LaunchRecord('steam:3', title: 'Celeste', at: t5),
          LaunchRecord('steam:4', title: 'Balatro', at: t6),
        ]);

        final container = ProviderContainer(
          overrides: [
            playTimeStoreProvider.overrideWithValue(playTimeStore),
            launchHistoryStoreProvider.overrideWithValue(historyStore),
            catalogApplicationsProvider.overrideWithValue([
              _app('1', 'Hades II'),
              _app('2', 'Elden Ring'),
              _app('3', 'Celeste'),
              _app('4', 'Balatro'),
              _app('5', 'Hollow Knight'),
              _app('6', 'Short Game'),
              _app('7', 'Dead Cells'),
              _app('8', 'No PlayTime Yet'),
            ]),
          ],
        );
        addTearDown(container.dispose);

        await container.read(playTimeProvider.future);
        await container.read(launchHistoryProvider.future);

        final stats = container.read(activityStatsProvider);

        // 10h + 25h + 5h + 1h30m + 1m + 59s + 2h = 43h 31m 59s
        expect(
          stats.totalPlayTime,
          const Duration(hours: 43, minutes: 31, seconds: 59),
        );
        // 7 games with positive play time + steam:8 from launch history = 8
        // (steam:zero ignored).
        expect(stats.playedGamesCount, 8);

        // Top 5 sorted descending by playTime; steam:5 (1m) pushed out by top 5,
        // steam:6 (59s) excluded.
        expect(stats.topGames, [
          GameActivityEntry(
            id: 'steam:2',
            title: 'Elden Ring',
            playTime: const Duration(hours: 25),
            lastPlayedAt: t4,
          ),
          GameActivityEntry(
            id: 'steam:1',
            title: 'Hades II',
            playTime: const Duration(hours: 10),
            lastPlayedAt: t2,
          ),
          GameActivityEntry(
            id: 'steam:3',
            title: 'Celeste',
            playTime: const Duration(hours: 5),
            lastPlayedAt: t5,
          ),
          const GameActivityEntry(
            id: 'steam:7',
            title: 'Dead Cells',
            playTime: Duration(hours: 2),
          ),
          GameActivityEntry(
            id: 'steam:4',
            title: 'Balatro',
            playTime: const Duration(minutes: 90),
            lastPlayedAt: t6,
          ),
        ]);

        // Recent launches capped at 5 in history order, with resolved titles
        // and play times.
        expect(stats.recentLaunches, [
          GameActivityEntry(
            id: 'steam:6',
            title: 'Short Game',
            playTime: const Duration(seconds: 59),
            lastPlayedAt: t1,
          ),
          GameActivityEntry(
            id: 'steam:1',
            title: 'Hades II',
            playTime: const Duration(hours: 10),
            lastPlayedAt: t2,
          ),
          GameActivityEntry(
            id: 'steam:8',
            title: 'No PlayTime Yet',
            playTime: Duration.zero,
            lastPlayedAt: t3,
          ),
          GameActivityEntry(
            id: 'steam:2',
            title: 'Elden Ring',
            playTime: const Duration(hours: 25),
            lastPlayedAt: t4,
          ),
          GameActivityEntry(
            id: 'steam:3',
            title: 'Celeste',
            playTime: const Duration(hours: 5),
            lastPlayedAt: t5,
          ),
        ]);
      },
    );

    test(
      'excludes games below 1 minute from topGames and includes exactly 1 minute',
      () {
        final stats = computeActivityStats(
          playTimes: const {
            'a': Duration(seconds: 59),
            'b': Duration(minutes: 1),
          },
          launchHistory: const [],
          catalogTitles: const {'a': 'Under', 'b': 'Exact'},
        );

        expect(stats.playedGamesCount, 2);
        expect(stats.topGames, const [
          GameActivityEntry(
            id: 'b',
            title: 'Exact',
            playTime: Duration(minutes: 1),
          ),
        ]);
      },
    );

    test(
      'resolves titles from catalogue, then LaunchRecord, then raw id',
      () async {
        final at = DateTime.utc(2026, 12, 25, 9);
        final container = ProviderContainer(
          overrides: [
            playTimeStoreProvider.overrideWithValue(
              MemoryPlayTimeStore(const {
                'steam:present': Duration(hours: 3),
                'steam:removed_with_title': Duration(hours: 2),
                'steam:removed_no_title': Duration(hours: 1),
              }),
            ),
            launchHistoryStoreProvider.overrideWithValue(
              MemoryLaunchHistoryStore.records([
                LaunchRecord('steam:present', title: 'Stale Name', at: at),
                LaunchRecord(
                  'steam:removed_with_title',
                  title: 'Saved Title',
                  at: at,
                ),
                LaunchRecord('steam:removed_no_title', at: at),
              ]),
            ),
            catalogApplicationsProvider.overrideWithValue([
              _app('present', 'Fresh Catalogue Title'),
            ]),
          ],
        );
        addTearDown(container.dispose);

        await container.read(playTimeProvider.future);
        await container.read(launchHistoryProvider.future);

        final stats = container.read(activityStatsProvider);
        expect(
          [for (final entry in stats.topGames) entry.title],
          ['Fresh Catalogue Title', 'Saved Title', 'steam:removed_no_title'],
        );
        expect(
          [for (final entry in stats.recentLaunches) entry.title],
          ['Fresh Catalogue Title', 'Saved Title', 'steam:removed_no_title'],
        );
      },
    );
  });
}
