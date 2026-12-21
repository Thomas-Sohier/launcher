// The line the home shows in the empty band under its row: what was launched
// last, how long ago, and only where the screen leaves room for it.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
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
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clockProvider.overrideWithValue(() => now),
          lastLaunchProvider.overrideWithValue(last),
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

    testWidgets('an entry without a time keeps its name only', (tester) async {
      await pump(tester, line(), last: const LaunchRecord('local:kodi'));
      expect(find.text('Dernier lancement : local:kodi'), findsOneWidget);
    });
  });

  group('band', () {
    // The real layout heights, so the band gets the room it really has.
    Widget home(Size size, {double uiScale = 1}) => MediaQuery(
      data: MediaQueryData(size: size),
      child: HomeScreen(
        settings: Settings(uiScale: uiScale),
        tilesBuilder: (_) => const SizedBox.expand(),
        dockBuilder: (m) => SizedBox(height: m.dockHeight),
        footerBuilder: (m) => SizedBox(height: m.footerHeight),
        statusBuilder: (m, _) => SizedBox(height: m.statusBarHeight),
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
