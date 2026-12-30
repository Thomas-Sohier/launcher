import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_network/launcher_network.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/diagnostics/application/log_reader_port.dart';
import 'package:switch_launcher/src/features/diagnostics/application/log_viewer_provider.dart';
import 'package:switch_launcher/src/features/diagnostics/models/log_entry.dart';
import 'package:switch_launcher/src/features/diagnostics/presentation/log_viewer_page.dart';
import 'package:switch_launcher/src/features/profile/application/activity_stats_provider.dart';
import 'package:switch_launcher/src/features/profile/presentation/activity_stats_page.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sidebar.dart';
import 'package:switch_launcher/src/features/settings/presentation/wifi_network_page.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/diagnostics_providers.dart';
import 'package:switch_launcher/src/shared/navigation/focus_scroll_tracker.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class _FakeLogReader implements LogReaderPort {
  const _FakeLogReader(this.entries);

  final List<LogEntry> entries;

  @override
  Future<List<LogEntry>> readRecent({int maxEntries = 500}) async => entries;
}

Widget _wrap(Widget child) => MaterialApp(
  home: LauncherScope(
    theme: LauncherTheme(accent: const Color(0xFF38BDF8)),
    strings: const AppStrings('en'),
    assetsRoot: '',
    child: LauncherStyleScope.settings(child: Scaffold(body: child)),
  ),
);

void main() {
  group('FocusScrollTracker', () {
    test('allocates, reuses, prunes and resets keys', () {
      final tracker = FocusScrollTracker();
      addTearDown(tracker.dispose);

      final k0 = tracker.keyFor(0);
      final k1 = tracker.keyFor(1);
      expect(tracker.keyFor(0), same(k0));
      expect(tracker.keyOrNull(1), same(k1));
      expect(tracker.keyOrNull(9), isNull);
      expect(tracker.keyCount, 2);

      final listA = tracker.keysForCount(4);
      final listB = tracker.keysForCount(4);
      expect(identical(listA, listB), isTrue);
      expect(tracker.keyCount, 4);
      expect(listA[0], same(k0));
      expect(listA[1], same(k1));

      tracker.pruneTo(2);
      expect(tracker.keyCount, 2);
      expect(tracker.keyOrNull(0), same(k0));
      expect(tracker.keyOrNull(2), isNull);

      tracker.resetKeys();
      expect(tracker.keyCount, 0);
      expect(tracker.keyOrNull(0), isNull);
    });

    testWidgets('scrolls to built item, returns to 0 on first, and estimates '
        'off-screen lazy items', (tester) async {
      final tracker = FocusScrollTracker();
      addTearDown(tracker.dispose);
      late BuildContext listContext;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 200,
              child: ListView.builder(
                controller: tracker.controller,
                itemCount: 40,
                itemExtent: 60,
                itemBuilder: (context, index) {
                  listContext = context;
                  return SizedBox(
                    key: tracker.keyFor(index),
                    height: 60,
                    child: Text('Row $index'),
                  );
                },
              ),
            ),
          ),
        ),
      );

      // Off-screen index uses fallbackItemCount estimate.
      tracker.scrollTo(
        39,
        context: listContext,
        animate: false,
        fallbackItemCount: 40,
      );
      await tester.pump();
      expect(tracker.controller.offset, greaterThan(0));

      // First index returns to 0.
      tracker.scrollTo(0, context: listContext, animate: false);
      await tester.pump();
      expect(tracker.controller.offset, 0);
    });
  });

  testWidgets('ActivityStatsPage scrolls to selectedIndex > 0 on open', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final now = DateTime(2026, 12, 30, 12);
    final games = [
      for (var i = 0; i < 5; i++)
        GameActivityEntry(
          id: 'g$i',
          title: 'Game $i',
          playTime: Duration(hours: 5 - i),
          lastPlayedAt: now.subtract(Duration(hours: i + 1)),
        ),
    ];
    final stats = ActivityStats(
      totalPlayTime: const Duration(hours: 15),
      playedGamesCount: 5,
      topGames: games,
      recentLaunches: games,
    );

    await tester.pumpWidget(
      ProviderScope(
        child: _wrap(ActivityStatsPage(selectedIndex: 11, fixedStats: stats)),
      ),
    );
    await tester.pumpAndSettle();

    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scrollable.position.pixels, greaterThan(0));
  });

  testWidgets('LogViewerPage opens at selectedIndex > 0 and does not rebuild '
      'filter bar on Up/Down moves', (tester) async {
    tester.view.physicalSize = const Size(960, 420);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final entries = [
      for (var i = 0; i < 30; i++)
        LogEntry(
          timestamp: DateTime(2026, 12, 30, 12, 0, i),
          level: i.isEven ? LogLevel.info : LogLevel.error,
          domain: i.isEven ? 'ui' : 'sway',
          message: 'Entry $i',
        ),
    ];
    final container = ProviderContainer(
      overrides: [
        logReaderPortProvider.overrideWithValue(_FakeLogReader(entries)),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _wrap(const LogViewerPage()),
      ),
    );
    await tester.pumpAndSettle();

    final rebuilt = <String, int>{};
    debugOnRebuildDirtyWidget = (element, _) {
      final type = element.widget.runtimeType.toString();
      rebuilt[type] = (rebuilt[type] ?? 0) + 1;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    expect(container.read(logViewerProvider.notifier).moveSelection(1), isTrue);
    await tester.pump();
    debugOnRebuildDirtyWidget = null;

    expect(rebuilt['_FilterBar'], isNull);
    expect(rebuilt['LogViewerPage'], isNull);
  });

  testWidgets('SettingsSidebar ignores out-of-range categoryIndex safely', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: _wrap(
          const SizedBox(
            width: 280,
            child: SettingsSidebar(
              fixedNav: SettingsNavState(categoryIndex: 999),
              fixedStructure: SettingsStructure(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'WifiNetworkPage keeps offset 0 when row 1 fits and scrolls when clipped',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const network = WifiNetwork(
        ssid: 'HomeNet',
        signalPercent: 80,
        saved: true,
        bands: {WifiBand.ghz2, WifiBand.ghz5},
      );
      const page = WifiPage(network);
      const wifiWidget = WifiNetworkPage(
        ssid: 'HomeNet',
        fixedNav: SettingsNavState(
          cursor: ContentCursor(
            1,
            subPage: WifiNetworkSubPage.fromHub('HomeNet', 0),
          ),
        ),
        fixedPage: page,
      );

      // Normal 720p viewport: row 1 fits, so the header stays unclipped at 0.
      await tester.pumpWidget(ProviderScope(child: _wrap(wifiWidget)));
      await tester.pumpAndSettle();
      var scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
      expect(scrollable.position.pixels, 0);

      // Constrained viewport height where row 1 extends past the bottom: scrolls.
      await tester.pumpWidget(
        ProviderScope(
          child: _wrap(const SizedBox(height: 260, child: wifiWidget)),
        ),
      );
      await tester.pumpAndSettle();
      scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
      expect(scrollable.position.pixels, greaterThan(0));
    },
  );
}
