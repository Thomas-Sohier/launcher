// The quick menu, the game configuration and Settings give the same result for
// the same choice: they share their write paths and their graphics rules.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_actions.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/game_config/presentation/game_config_view.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_graphics_tab.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

import 'support/game_config_preview.dart';

class _Config extends ConfigNotifier {
  @override
  Future<LauncherConfig> build() async =>
      LauncherConfig(settings: const Settings(), sections: const []);
}

class _Display implements DisplayPerfPort {
  _Display(this.rates);

  final List<int> rates;
  final log = <String>[];
  int fps = 0;
  int rate = 144;
  bool refusesRate = false;

  @override
  Future<DisplayPerfState> read() async =>
      DisplayPerfState(fpsLimit: fps, refreshRate: rate, screenRates: rates);

  @override
  Future<void> setFpsLimit(int value) async {
    log.add('fps:$value');
    fps = value;
  }

  @override
  Future<void> setRefreshRate(int value) async {
    log.add('rate:$value');
    if (refusesRate) {
      throw const DisplayPerfException(
        DisplayPerfSetting.refreshRate,
        'refused',
      );
    }
    rate = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

/// The three places a frame limit is chosen from.
enum _Screen { quickMenu, gameConfig, settings }

class _FixedPerf extends PerfMenuNotifier {
  @override
  PerfMenuState build() => const PerfMenuState(
    display: DisplayPerfState(scalingFilter: ScalingFilter.fsr),
  );
}

void main() {
  final game = previewGame('prey', 'Prey');
  final limit = GameConfigPerfItem(field: PerfField.fpsLimit);

  Future<(ProviderContainer, _Display, MemoryPerfProfileStore)> open({
    List<int> rates = const [60, 144],
    PerfProfiles profiles = PerfProfiles.empty,
  }) async {
    final display = _Display(rates);
    final store = MemoryPerfProfileStore(profiles);
    final c = ProviderContainer(
      overrides: [
        configProvider.overrideWith(_Config.new),
        catalogApplicationsProvider.overrideWithValue([game]),
        enhancementPortsProvider.overrideWithValue(const []),
        perfProfileStoreProvider.overrideWithValue(store),
        displayPerfPortProvider.overrideWithValue(display),
      ],
    );
    addTearDown(c.dispose);
    await c.read(configProvider.future);
    await c.read(perfProfilesProvider.future);
    await c.read(perfMenuProvider.notifier).load();
    return (c, display, store);
  }

  /// Chooses 30 images per second, from the home.
  Future<void> choose(
    ProviderContainer c,
    _Screen screen, {
    CatalogApplication? of,
  }) async {
    final actions = c.read(gameConfigActionsProvider);
    switch (screen) {
      case _Screen.quickMenu:
        final menu = c.read(perfMenuProvider.notifier);
        await menu.load(appId: of?.id);
        await menu.select(QuickRow.fpsLimit, 30);
      case _Screen.gameConfig:
        final nav = c.read(gameConfigNavProvider.notifier);
        if (of != null) nav.openForGame(of);
        await actions.setValue(limit, 30);
      case _Screen.settings:
        await actions.setGlobalField(PerfField.fpsLimit, 30);
    }
    await pumpEventQueue();
  }

  group('a frame limit brings the same refresh rate from every screen', () {
    for (final screen in _Screen.values) {
      test('global, ${screen.name}', () async {
        final (c, display, store) = await open();
        await choose(c, screen);
        expect(store.profiles.global.fpsLimit, 30);
        expect(store.profiles.global.refreshRate, 60);
        expect(display.log, ['fps:30', 'rate:60']);
      });

      test('unknown screen rates, ${screen.name}', () async {
        final (c, display, store) = await open(rates: const []);
        await choose(c, screen);
        expect(store.profiles.global.fpsLimit, 30);
        expect(store.profiles.global.refreshRate, isNull);
        expect(display.log, ['fps:30']);
      });

      test('refused by the screen, ${screen.name}', () async {
        final (c, display, store) = await open();
        display.refusesRate = true;
        try {
          await choose(c, screen);
        } on DisplayPerfException {
          // The quick menu input words it; the others toast it themselves.
        }
        expect(store.profiles.global.fpsLimit, isNull);
        expect(store.profiles.global.refreshRate, isNull);
      });
    }

    for (final screen in [_Screen.quickMenu, _Screen.gameConfig]) {
      test('of a game, ${screen.name}', () async {
        final (c, _, store) = await open();
        await choose(c, screen, of: game);
        expect(store.profiles.apps[game.id]?.fpsLimit, 30);
        expect(store.profiles.apps[game.id]?.refreshRate, 60);
        expect(store.profiles.global.fpsLimit, isNull);
      });
    }
  });

  group('back to inherit', () {
    Future<GamePerfProfile?> reset(GamePerfProfile own) async {
      final (c, _, store) = await open(
        profiles: PerfProfiles(apps: {game.id: own}),
      );
      c.read(gameConfigNavProvider.notifier).openForGame(game);
      await c.read(gameConfigActionsProvider).reset(limit);
      await pumpEventQueue();
      return store.profiles.apps[game.id];
    }

    test('takes back the rate the limit had brought', () async {
      final own = await reset(
        const GamePerfProfile(fpsLimit: 30, refreshRate: 60),
      );
      expect(own?.fpsLimit, isNull);
      expect(own?.refreshRate, isNull);
    });

    test('keeps a rate chosen on its own, and makes none up', () async {
      expect(
        (await reset(
          const GamePerfProfile(fpsLimit: 30, refreshRate: 144),
        ))?.refreshRate,
        144,
      );
      expect(
        (await reset(const GamePerfProfile(fpsLimit: 30)))?.refreshRate,
        isNull,
      );
    });
  });

  group('both graphics screens say the same', () {
    Future<void> show(WidgetTester tester, Map<String, String> chosen) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...gameConfigPreview(
              category: GameConfigCategory.graphics,
              global: GamePerfProfile(
                scalingFilter: ScalingFilter.fsr,
                enhancements: chosen,
              ),
              language: 'en',
            ),
            perfMenuProvider.overrideWith(_FixedPerf.new),
          ],
          child: MaterialApp(
            home: LauncherScope(
              theme: LauncherTheme(accent: const Color(0xFF22D3EE)),
              strings: const AppStrings('en'),
              assetsRoot: '',
              child: const Scaffold(
                body: Row(
                  children: [
                    SizedBox(width: 880, child: GameConfigPage()),
                    Expanded(
                      child: LauncherStyleScope.modal(
                        child: Column(
                          children: [
                            QuickPipelineBar(),
                            QuickGraphicsWarnings(),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    const fsr = 'Gamescope FSR is active with OptiScaler.';
    const frames = 'MAKO and OptiScaler frame generation are both active.';

    testWidgets('MAKO without output is off, OptiScaler on Auto idle', (
      tester,
    ) async {
      await show(tester, const {
        'mako': 'on',
        'mako_output': 'off',
        'optiscaler_frame_gen': 'optifg',
      });
      expect(find.text('MAKO · Off'), findsNWidgets(2));
      expect(find.textContaining(fsr), findsNothing);
      expect(find.textContaining(frames), findsNothing);
    });

    testWidgets('both conflicts show on both', (tester) async {
      await show(tester, const {
        'mako': 'on',
        'mako_output': 'x2',
        'optiscaler_upscaler': 'fsr31',
        'optiscaler_frame_gen': 'optifg',
      });
      expect(find.textContaining(fsr), findsNWidgets(2));
      expect(find.textContaining(frames), findsNWidgets(2));
    });
  });
}
