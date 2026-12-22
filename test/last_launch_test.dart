// The line the home shows in the empty band under its row: what was launched
// last, how long ago, and only where the screen leaves room for it.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/home/models/home_layout.dart';
import 'package:switch_launcher/src/features/home/presentation/home_screen.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/last_launch_line.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

void main() {
  final now = DateTime(2026, 10, 22, 15, 7);

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    LaunchRecord? last,
    String language = 'fr',
    DateTime Function()? clock,
    Map<String, Duration> played = const {},
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clockProvider.overrideWithValue(clock ?? () => now),
          lastLaunchProvider.overrideWithValue(last),
          playTimeStoreProvider.overrideWithValue(MemoryPlayTimeStore(played)),
        ],
        child: MaterialApp(
          home: LauncherScope(
            theme: LauncherTheme(accent: const Color(0xFF00E5FF)),
            strings: AppStrings(language),
            assetsRoot: '',
            child: LauncherStyleScope(
              unit: ResponsiveMetrics.of(const Size(1920, 1080)).scale,
              child: Scaffold(
                body: Align(alignment: Alignment.topLeft, child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget line() => const LastLaunchLine();

  group('Last launch line', () {
    testWidgets('says nothing until an application has been launched', (
      tester,
    ) async {
      await pump(tester, line());
      expect(find.byType(Text), findsNothing);
    });

    testWidgets('names the application and how long ago', (tester) async {
      await pump(
        tester,
        line(),
        last: LaunchRecord(
          'local:retroarch',
          title: 'RetroArch',
          at: now.subtract(const Duration(hours: 2)),
        ),
      );
      expect(
        find.text('Dernier lancement : RetroArch · il y a 2 h'),
        findsOneWidget,
      );
    });

    testWidgets('is translated', (tester) async {
      await pump(
        tester,
        line(),
        language: 'en',
        last: LaunchRecord(
          'local:retroarch',
          title: 'RetroArch',
          at: now.subtract(const Duration(minutes: 12)),
        ),
      );
      expect(
        find.text('Last launched: RetroArch · 12 min ago'),
        findsOneWidget,
      );
    });

    testWidgets('adds the time played of that application only', (
      tester,
    ) async {
      await pump(
        tester,
        line(),
        last: LaunchRecord(
          'local:retroarch',
          title: 'RetroArch',
          at: now.subtract(const Duration(hours: 2)),
        ),
        played: const {
          'local:retroarch': Duration(hours: 12, minutes: 5),
          'local:kodi': Duration(hours: 3),
        },
      );
      await tester.pump();
      expect(
        find.text('Dernier lancement : RetroArch · il y a 2 h · 12 h jouées'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    test('formats the time played', () {
      const fr = AppStrings('fr');
      expect(fr.played(const Duration(seconds: 59)), isNull);
      expect(fr.played(const Duration(minutes: 1)), '1 min jouées');
      expect(fr.played(const Duration(minutes: 25)), '25 min jouées');
      expect(fr.played(const Duration(hours: 1)), '1 h jouées');
      expect(fr.played(const Duration(minutes: 65)), '1 h 05 jouées');
      expect(fr.played(const Duration(minutes: 90)), '1 h 30 jouées');
      expect(fr.played(const Duration(hours: 9, minutes: 59)), '9 h 59 jouées');
      expect(fr.played(const Duration(hours: 10, minutes: 59)), '10 h jouées');
      expect(fr.played(const Duration(hours: 250)), '250 h jouées');
      expect(
        const AppStrings('en').played(const Duration(minutes: 90)),
        '1 h 30 played',
      );
    });

    testWidgets('an entry without a time keeps its name only', (tester) async {
      await pump(tester, line(), last: const LaunchRecord('local:kodi'));
      expect(find.text('Dernier lancement : local:kodi'), findsOneWidget);
    });
  });

  testWidgets('the age follows the clock while the home stays idle', (
    tester,
  ) async {
    var time = DateTime(2026, 10, 22, 12);
    await pump(
      tester,
      line(),
      clock: () => time,
      last: LaunchRecord('a', title: 'Kodi', at: DateTime(2026, 10, 22, 10)),
    );
    expect(find.text('Dernier lancement : Kodi · il y a 2 h'), findsOneWidget);

    time = DateTime(2026, 10, 22, 17);
    await tester.pump(const Duration(minutes: 1));

    expect(find.text('Dernier lancement : Kodi · il y a 7 h'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('band', () {
    // The real layout heights, so the band gets the room it really has.
    Widget home(Size size, {double uiScale = 1}) => MediaQuery(
      data: MediaQueryData(size: size),
      child: HomeScreen(
        layout: HomeLayout(uiScale: uiScale),
        tilesBuilder: (_) => const SizedBox.expand(),
        dockBuilder: (m) => SizedBox(height: m.dockHeight),
        footerBuilder: (m) => SizedBox(height: m.footerHeight),
        statusBuilder: (m) => SizedBox(height: m.statusBarHeight),
        bandBuilder: (_) => const Text('BAND'),
        selectedFolder: null,
      ),
    );

    testWidgets('is drawn where the screen leaves room for it', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1920, 1080);
      addTearDown(tester.view.reset);
      await pump(tester, home(const Size(1920, 1080)));
      expect(find.text('BAND'), findsOneWidget);
    });

    testWidgets('is dropped on a small screen at 150 %', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1280, 720);
      addTearDown(tester.view.reset);
      await pump(tester, home(const Size(1280, 720), uiScale: 1.5));
      expect(find.text('BAND'), findsNothing);
    });
  });
}
