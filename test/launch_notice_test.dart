import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/home/application/launch_profile_latch.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/launch_notice.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

void main() {
  group('LaunchNotice', () {
    LifecycleSnapshot snapshot(LifecycleState state, {bool launching = true}) =>
        LifecycleSnapshot(
          state: state,
          applicationId: 'retroarch',
          title: 'RetroArch',
          launching: launching,
        );

    /// Mounts the notice on a stream the test drives, like the lifecycle
    /// provider does; returns the sink.
    Future<StreamController<LifecycleSnapshot?>> pump(
      WidgetTester tester, {
      LifecycleSnapshot? initial,
      String language = 'fr',
      GamePerfProfile? profile,
    }) async {
      final store = MemoryPerfProfileStore();
      if (profile != null) {
        await store.write(PerfProfiles(apps: {'retroarch': profile}));
      }
      final events = StreamController<LifecycleSnapshot?>();
      addTearDown(events.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lifecycleSnapshotProvider.overrideWith((ref) => events.stream),
            perfProfileStoreProvider.overrideWithValue(store),
          ],
          child: MaterialApp(
            home: LauncherScope(
              theme: LauncherTheme(accent: const Color(0xFF00E5FF)),
              strings: AppStrings(language),
              assetsRoot: '',
              child: const Scaffold(
                body: SizedBox.expand(child: LaunchNotice()),
              ),
            ),
          ),
        ),
      );
      events.add(initial);
      await tester.pump();
      // The fade in, so the frame under test is the settled one.
      await tester.pump(const Duration(milliseconds: 200));
      return events;
    }

    testWidgets('names the application while it starts', (tester) async {
      await pump(tester, initial: snapshot(LifecycleState.starting));
      expect(find.text('RetroArch'), findsOneWidget);
      expect(find.text('Démarrage…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('is translated and announced', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(
        tester,
        initial: snapshot(LifecycleState.starting),
        language: 'en',
      );
      expect(find.text('Starting…'), findsOneWidget);
      expect(find.bySemanticsLabel('Launching: RetroArch'), findsOneWidget);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('shows before the process exists (Steam client starting)', (
      tester,
    ) async {
      await pump(tester, initial: snapshot(LifecycleState.stopped));
      expect(find.text('RetroArch'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('stays while the game runs, leaves when the veil drops', (
      tester,
    ) async {
      final events = await pump(
        tester,
        initial: snapshot(LifecycleState.starting),
      );
      events.add(snapshot(LifecycleState.running));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // Window found, game maybe not drawing yet: the veil stays behind it.
      expect(find.text('RetroArch'), findsOneWidget);

      // Back at the launcher (Guide, quick menu, exit): the scrim goes.
      events.add(snapshot(LifecycleState.running, launching: false));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('RetroArch'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('stays out of the way without a session', (tester) async {
      await pump(tester, initial: null);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Démarrage…'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    // The launcher keeps the screen when the window never comes up: the state
    // leaves `starting` on its own, so the scrim must not linger.
    testWidgets('a start that never correlates does not paint', (tester) async {
      final events = await pump(
        tester,
        initial: snapshot(LifecycleState.starting),
      );
      events.add(snapshot(LifecycleState.stopping, launching: false));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Démarrage…'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('sums up the game profile and offers Y', (tester) async {
      await pump(
        tester,
        initial: snapshot(LifecycleState.starting),
        profile: const GamePerfProfile(
          fpsLimit: 60,
          tdpWatts: 15,
          scalingFilter: ScalingFilter.fsr,
        ),
      );
      expect(find.text('Profil : 60 FPS · 15 W · FSR'), findsOneWidget);
      expect(find.text('Profil du jeu'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a fixed mode leaves the unused power limit out', (
      tester,
    ) async {
      await pump(
        tester,
        initial: snapshot(LifecycleState.starting),
        profile: const GamePerfProfile(
          performanceProfile: 'balanced',
          tdpWatts: 15,
        ),
      );
      expect(find.text('Profil : Équilibré'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('no profile line without a profile; Y is acknowledged', (
      tester,
    ) async {
      await pump(tester, initial: snapshot(LifecycleState.starting));
      expect(find.textContaining('Profil'), findsNothing);
      ProviderScope.containerOf(
        tester.element(find.byType(LaunchNotice)),
      ).read(launchProfileLatchProvider.notifier).request('retroarch');
      await tester.pump();
      expect(
        find.text('Le profil du jeu s’ouvrira au démarrage'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    });
  });
}
