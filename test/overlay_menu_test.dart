import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/overlay/presentation/overlay_menu.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

/// The smallest valid PNG: enough for the decoder to accept the cover.
const List<int> _onePxPng = [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];

void main() {
  final now = DateTime(2026, 10, 22, 15, 7);

  group('OverlayMenu', () {
    Future<void> pump(
      WidgetTester tester, {
      DateTime? pausedSince,
      Uri? artwork,
      String language = 'en',
      DateTime? startedAt,
      double uiScale = 1,
    }) async {
      // The header freezes its pause instant when it mounts: a fresh tree per
      // case, or the second pump would keep the first one's `pausedSince`.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWithValue(Settings(uiScale: uiScale)),
            guideApplicationIdProvider.overrideWithValue('local:retroarch'),
            switchCandidatesProvider.overrideWithValue(const []),
            launchHistoryStoreProvider.overrideWithValue(
              MemoryLaunchHistoryStore.records([
                LaunchRecord('local:retroarch', at: startedAt),
              ]),
            ),
            themeProvider.overrideWithValue(
              LauncherTheme(accent: const Color(0xFF00E5FF)),
            ),
            clockProvider.overrideWithValue(() => now),
            stringsProvider.overrideWithValue(AppStrings(language)),
          ],
          child: MaterialApp(
            home: LauncherScopeHost(
              child: OverlayMenu(
                appTitle: 'RetroArch',
                artwork: artwork,
                pausedSince: pausedSince,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('says how long the session has been paused', (tester) async {
      await pump(
        tester,
        pausedSince: now.subtract(const Duration(seconds: 20)),
      );
      expect(find.text('Paused'), findsOneWidget);

      await pump(
        tester,
        pausedSince: now.subtract(const Duration(minutes: 12)),
      );
      expect(find.text('Paused for 12 min'), findsOneWidget);

      await pump(tester, pausedSince: now.subtract(const Duration(hours: 2)));
      expect(find.text('Paused for 2 h'), findsOneWidget);

      await pump(tester, pausedSince: now.subtract(const Duration(days: 3)));
      expect(find.text('Paused for 3 d'), findsOneWidget);
    });

    testWidgets('adds the session duration when the start is known', (
      tester,
    ) async {
      final start = now.subtract(const Duration(hours: 1, minutes: 12));
      await pump(
        tester,
        startedAt: start,
        pausedSince: now.subtract(const Duration(minutes: 3)),
      );
      await tester.pump();
      expect(find.text('Paused for 3 min · session of 1 h 12'), findsOneWidget);

      await pump(tester, startedAt: start, language: 'fr');
      await tester.pump();
      expect(find.text('En pause · session de 1 h 12'), findsOneWidget);
    });

    testWidgets('rows, secondary line and Y hint are translated', (
      tester,
    ) async {
      await pump(tester, language: 'fr');
      for (final label in [
        'Reprendre',
        'Retour au launcher',
        'Jeu gardé en pause',
        'Profil du jeu',
        'Mettre en veille',
        'Fermer le jeu',
      ]) {
        expect(find.text(label), findsAtLeastNWidgets(1), reason: label);
      }
      expect(find.text('Changer de jeu'), findsNothing);
    });

    testWidgets('docks on the left, full height', (tester) async {
      await pump(tester);
      // Past the slide in from the left edge.
      await tester.pump(const Duration(milliseconds: 500));
      final panel = tester.getRect(find.byKey(const ValueKey('overlay-panel')));
      expect(panel.left, 0);
      expect(
        panel.height,
        tester.view.physicalSize.height / tester.view.devicePixelRatio,
      );
    });

    for (final size in const [Size(1280, 720), Size(2560, 1600)]) {
      for (final scale in const [1.0, 1.25, 1.5]) {
        testWidgets('fits ${size.width.toInt()} at $scale', (tester) async {
          tester.view
            ..devicePixelRatio = 1
            ..physicalSize = size;
          addTearDown(tester.view.reset);
          await pump(tester, uiScale: scale);
          final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
          // Only the smallest screen at the largest size may scroll.
          if (size.height > 720 || scale < 1.5) {
            expect(scroll.position.maxScrollExtent, 0);
          }
          final element = tester.element(find.byType(OverlayMenu));
          ProviderScope.containerOf(
            element,
          ).read(overlayProvider.notifier).show(OverlayChoice.quit);
          await tester.pump();
          await tester.pump();
          final body = tester.getRect(find.byType(Scrollable));
          final row = tester.getRect(find.text('Close game'));
          expect(body.contains(row.topLeft), isTrue);
          expect(body.contains(row.bottomRight), isTrue);
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('is translated', (tester) async {
      await pump(
        tester,
        pausedSince: now.subtract(const Duration(minutes: 12)),
        language: 'fr',
      );
      expect(find.text('En pause depuis 12 min'), findsOneWidget);
      expect(find.text('Reprendre'), findsOneWidget);
    });

    testWidgets('the header shows the cover, or the state icon', (
      tester,
    ) async {
      // No cover at all: the state icon, never an empty box.
      await pump(tester);
      expect(find.byIcon(Icons.pause_circle_filled_rounded), findsOneWidget);
      expect(find.byType(Image), findsNothing);

      // A cover is drawn from the file; an unreadable one falls back to the
      // same icon through its error builder (not reachable without real I/O
      // in a widget test, the golden covers the drawn case).
      final dir = Directory.systemTemp.createTempSync('overlay_cover');
      addTearDown(() => dir.deleteSync(recursive: true));
      final cover = File('${dir.path}/cover.png')..writeAsBytesSync(_onePxPng);
      await pump(tester, artwork: Uri.file(cover.path));
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('the button hints live inside the panel', (tester) async {
      await pump(tester);
      final panel = tester.getRect(find.byKey(const ValueKey('overlay-panel')));
      for (final hint in [find.text('Back'), find.text('OK')]) {
        final hintRect = tester.getRect(hint);
        expect(panel.contains(hintRect.topLeft), isTrue);
        expect(panel.contains(hintRect.bottomRight), isTrue);
      }
    });
  });
}
