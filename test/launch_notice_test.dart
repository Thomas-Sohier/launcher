import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/energy/application/energy_log.dart';
import 'package:switch_launcher/src/features/energy/models/energy_forecast.dart';
import 'package:switch_launcher/src/features/energy/models/game_energy.dart';
import 'package:switch_launcher/src/features/home/application/launch_profile_latch.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/launch_notice.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

void main() {
  group('LaunchNotice', () {
    LifecycleSnapshot snapshot(
      LifecycleState state, {
      bool launching = true,
      String id = 'retroarch',
      String title = 'RetroArch',
    }) => FollowedSession(
      state: state,
      applicationId: id,
      title: title,
      launching: launching,
    );

    /// Mounts the notice on a stream the test drives, like the lifecycle
    /// provider does; returns the sink.
    Future<StreamController<LifecycleSnapshot?>> pump(
      WidgetTester tester, {
      LifecycleSnapshot? initial,
      String language = 'fr',
      GamePerfProfile? profile,

      /// Artwork of the application in the catalogue; without one it is not
      /// in the catalogue at all.
      String? artwork,
      BatteryStatus? battery,
      Map<String, GameEnergy> energy = const {},
      bool animations = true,
      ValueChanged<TouchTarget>? onTouch,
      double uiScale = 1,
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
            if (battery != null)
              batteryPortProvider.overrideWithValue(_FixedBattery(battery)),
            energyLogStoreProvider.overrideWithValue(
              MemoryEnergyLogStore(energy),
            ),
            catalogApplicationsProvider.overrideWithValue([
              if (artwork != null)
                CatalogApplicationAdapter(
                  namespace: 'local',
                  sourceId: 'retroarch',
                  source: const CatalogSource(kind: CatalogSourceKind.manual),
                  title: 'RetroArch',
                  artwork: Uri.file(artwork),
                  launchSpec: const ApplicationLaunchSpec(
                    executable: 'retroarch',
                  ),
                ),
            ]),
          ],
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: !animations),
              child: child!,
            ),
            home: LauncherScope(
              theme: LauncherTheme(accent: const Color(0xFF38BDF8)),
              strings: AppStrings(language),
              assetsRoot: '',
              uiScale: uiScale,
              child: onTouch == null
                  ? const Scaffold(body: SizedBox.expand(child: LaunchNotice()))
                  : TouchInput(
                      onTouch: onTouch,
                      child: const Scaffold(
                        body: SizedBox.expand(child: LaunchNotice()),
                      ),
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
      expect(find.byType(LaunchProgressBar), findsOneWidget);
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
      addTearDown(events.close);
      events.add(snapshot(LifecycleState.running));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // Window found, game maybe not drawing yet: the veil stays behind it.
      expect(find.text('RetroArch'), findsOneWidget);

      // Back at the launcher (Guide, quick menu, exit): the scrim goes.
      events.add(snapshot(LifecycleState.running, launching: false));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('RetroArch'), findsNothing);
      expect(find.byType(LaunchProgressBar), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('draws nothing once the game has the screen', (tester) async {
      final events = await pump(
        tester,
        initial: snapshot(LifecycleState.starting),
      );
      addTearDown(events.close);
      // A long start never comes to rest.
      await tester.pump(const Duration(seconds: 60));
      expect(tester.binding.hasScheduledFrame, isTrue);

      // The bar runs out, for a game whose window precedes its first frame.
      events.add(snapshot(LifecycleState.running));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump(const Duration(seconds: 20));
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(find.byType(LaunchScreen), findsOneWidget);

      // The next start moves again.
      events.add(snapshot(LifecycleState.starting, title: 'Autre'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 60));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('stays out of the way without a session', (tester) async {
      await pump(tester);
      expect(find.byType(LaunchProgressBar), findsNothing);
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
      addTearDown(events.close);
      events.add(snapshot(LifecycleState.stopping, launching: false));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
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

    /// Lets the image file be read and decoded, then draws it.
    Future<void> decode(WidgetTester tester) async {
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
    }

    final fixtures = '${Directory.current.path}/test/fixtures/launch';

    /// The sharp artwork and its blurred backdrop.
    Finder pictures() => find.byType(RawImage);

    testWidgets('shows the artwork undistorted over its blurred copy', (
      tester,
    ) async {
      for (final name in ['landscape', 'portrait']) {
        await pump(
          tester,
          initial: snapshot(LifecycleState.starting, id: 'local:retroarch'),
          artwork: '$fixtures/$name.png',
        );
        await decode(tester);
        expect(pictures(), findsNWidgets(2));
        expect(find.byType(AppPlaceholderCover), findsNothing);
        final sharp = tester.widget<RawImage>(pictures().last);
        final size = tester.getSize(pictures().last);
        expect(
          size.width / size.height,
          closeTo(sharp.image!.width / sharp.image!.height, .01),
        );
        // The backdrop is blurred from a small copy.
        expect(tester.widget<RawImage>(pictures().first).image!.width, 128);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('an unreadable artwork falls back to the generated cover', (
      tester,
    ) async {
      await pump(
        tester,
        initial: snapshot(LifecycleState.starting, id: 'local:retroarch'),
        artwork: '$fixtures/missing.png',
      );
      await decode(tester);
      expect(find.byType(AppPlaceholderCover), findsOneWidget);
      expect(pictures(), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an application out of the catalogue gets the cover', (
      tester,
    ) async {
      await pump(tester, initial: snapshot(LifecycleState.starting));
      expect(find.byType(AppPlaceholderCover), findsOneWidget);
      expect(find.text('RetroArch'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the latched Y replaces its hint without moving the rest', (
      tester,
    ) async {
      await pump(
        tester,
        initial: snapshot(LifecycleState.starting),
        profile: const GamePerfProfile(fpsLimit: 60),
      );
      List<Offset> positions() => [
        for (final text in ['RetroArch', 'Démarrage…', 'Annuler'])
          tester.getCenter(find.text(text)),
      ];
      final before = positions();
      ProviderScope.containerOf(
        tester.element(find.byType(LaunchNotice)),
      ).read(launchProfileLatchProvider.notifier).request('retroarch');
      await tester.pump();
      expect(find.text('Profil du jeu'), findsNothing);
      expect(find.text('Profil : 60 FPS'), findsOneWidget);
      expect(
        find.text('Le profil du jeu s’ouvrira au démarrage'),
        findsOneWidget,
      );
      expect(positions(), before);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the drawn B and Y act by touch', (tester) async {
      final touched = <TouchTarget>[];
      await pump(
        tester,
        initial: snapshot(LifecycleState.starting),
        profile: const GamePerfProfile(fpsLimit: 60),
        onTouch: touched.add,
      );
      await tester.tap(find.text('Annuler'));
      await tester.tap(find.text('Profil du jeu'));
      expect(touched, const [TouchKey(NavKey.b), TouchKey(NavKey.y)]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('without animations everything is in place at once', (
      tester,
    ) async {
      final events = await pump(
        tester,
        initial: snapshot(LifecycleState.starting),
        animations: false,
      );
      addTearDown(events.close);
      expect(find.byType(LaunchProgressBar), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
      events.add(snapshot(LifecycleState.running, launching: false));
      // The stream event, then the frame without the screen.
      await tester.pump();
      await tester.pump();
      expect(find.byType(LaunchScreen), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a long title fits a small screen at 150 %', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1280, 720);
      addTearDown(tester.view.reset);
      final title = 'Un titre vraiment très long ' * 8;
      for (final name in ['landscape', 'portrait']) {
        await pump(
          tester,
          initial: snapshot(
            LifecycleState.starting,
            id: 'local:retroarch',
            title: title,
          ),
          artwork: '$fixtures/$name.png',
          profile: const GamePerfProfile(fpsLimit: 60),
          uiScale: 1.5,
        );
        await decode(tester);
        expect(tester.takeException(), isNull);
        expect(tester.widget<Text>(find.text(title)).maxLines, 2);
        expect(tester.getSize(pictures().last).height, greaterThan(100));
        await tester.pumpWidget(const SizedBox());
      }
    });

    test(
      'estimateRemainingBattery uses TDP forecast or measured game average',
      () {
        final log = {
          'retroarch': GameEnergy({
            const EnergyKey(tdpWatts: 10): const PowerAverage(
              minutes: 20,
              watts: 15,
            ),
          }),
        };
        // 50% of 60 Wh = 30 Wh; at 15 W => 2 h 00.
        expect(
          estimateRemainingBattery(
            log,
            game: 'retroarch',
            percent: 50,
            fullWattHours: 60,
          ),
          const Duration(hours: 2),
        );
        // With custom TDP 10 W => same 15 W => 2 h 00.
        expect(
          estimateRemainingBattery(
            log,
            game: 'other',
            percent: 50,
            fullWattHours: 60,
            tdpWatts: 10,
          ),
          const Duration(hours: 2),
        );
        // Unknown game without TDP or missing capacity returns null.
        expect(
          estimateRemainingBattery(
            log,
            game: 'other',
            percent: 50,
            fullWattHours: 60,
          ),
          isNull,
        );
        expect(
          estimateRemainingBattery(
            log,
            game: 'retroarch',
            percent: 50,
            fullWattHours: null,
          ),
          isNull,
        );
      },
    );

    testWidgets('shows battery estimate on battery in EN and FR', (
      tester,
    ) async {
      final energy = {
        'retroarch': GameEnergy({
          const EnergyKey(tdpWatts: 10): const PowerAverage(
            minutes: 20,
            watts: 15,
          ),
        }),
      };
      // 50% of 60 Wh = 30 Wh at 15 W => 2 h 00.
      await pump(
        tester,
        initial: snapshot(LifecycleState.starting),
        language: 'en',
        battery: const BatteryStatus(percent: 50, fullWattHours: 60),
        energy: energy,
      );
      await tester.pump();
      expect(find.text('~2 h 00 est.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      await pump(
        tester,
        initial: snapshot(LifecycleState.starting),
        battery: const BatteryStatus(percent: 50, fullWattHours: 60),
        energy: energy,
      );
      await tester.pump();
      expect(find.text('~2 h 00 estimées'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('hides battery estimate while charging or without forecast', (
      tester,
    ) async {
      final energy = {
        'retroarch': GameEnergy({
          const EnergyKey(tdpWatts: 10): const PowerAverage(
            minutes: 20,
            watts: 15,
          ),
        }),
      };
      await pump(
        tester,
        initial: snapshot(LifecycleState.starting),
        language: 'en',
        battery: const BatteryStatus(
          percent: 50,
          charge: BatteryCharge.charging,
          fullWattHours: 60,
        ),
        energy: energy,
      );
      expect(find.textContaining('est.'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      await pump(
        tester,
        initial: snapshot(LifecycleState.starting),
        language: 'en',
        battery: const BatteryStatus(percent: 50, fullWattHours: 60),
      );
      expect(find.textContaining('est.'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });
}

class _FixedBattery implements BatteryPort {
  const _FixedBattery(this.status);

  final BatteryStatus status;

  @override
  Stream<BatteryStatus?> watch() => Stream.value(status);

  @override
  Future<void> dispose() async {}
}
