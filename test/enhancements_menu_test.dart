// Game Configuration enhancement rows and quick menu pins, driven by keys.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/fsr4.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_values.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_nav_state.dart';
import 'package:switch_launcher/src/features/settings/models/settings_row_action.dart';
import 'package:switch_launcher/src/features/settings/models/settings_schema.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

import 'support/game_config_items.dart';

class _Config extends ConfigNotifier {
  _Config(this.initial);

  final Settings initial;

  @override
  Future<LauncherConfig> build() async =>
      LauncherConfig(settings: initial, sections: const []);

  @override
  Future<void> saveSettings(Settings settings) async =>
      state = AsyncData(LauncherConfig(settings: settings, sections: const []));
}

class _Port implements EnhancementPort {
  _Port(
    this.system, {
    this.state = EnhancementStatus.detected,
    this.flatpak = EnhancementStatus.detected,
  });

  @override
  final Enhancement system;
  EnhancementStatus state;
  final EnhancementStatus flatpak;

  final updates = <EnhancementValues>[];
  bool broken = false;

  @override
  Future<EnhancementStatus> status() async => state;

  @override
  Future<EnhancementStatus> statusOf(EnhancementOption option) async => flatpak;

  @override
  Future<String?> obstacle(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  ) async => spec.executable == 'steam' ? 'Off for Steam games' : null;

  @override
  Future<ApplicationLaunchSpec> prepare(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  ) async => values.isOn(system.options.first)
      ? spec.copyWith(executable: 'wrapped')
      : spec;

  @override
  Future<void> update(EnhancementValues values) async {
    if (broken) {
      throw const EnhancementException('The MAKO profile could not be written');
    }
    updates.add(values);
  }
}

CatalogApplication _game(CatalogSourceKind kind) => CatalogApplicationAdapter(
  namespace: 'local',
  sourceId: 'prey',
  title: 'Prey',
  source: CatalogSource(kind: kind),
  launchSpec: ApplicationLaunchSpec(
    executable: kind == CatalogSourceKind.steam ? 'steam' : 'prey',
  ),
);

void main() {
  late _Port port;

  Future<ProviderContainer> open({
    Settings settings = const Settings(enhancements: {'mako': 'on'}),
    EnhancementStatus status = EnhancementStatus.detected,
    EnhancementStatus flatpak = EnhancementStatus.detected,
  }) async {
    port = _Port(mako, state: status, flatpak: flatpak);
    final container = ProviderContainer(
      overrides: [
        configProvider.overrideWith(() => _Config(settings)),
        assetsRootProvider.overrideWithValue('/unused'),
        enhancementPortsProvider.overrideWithValue([port]),
      ],
    );
    addTearDown(container.dispose);
    await container.read(configProvider.future);
    await container.read(perfProfilesProvider.future);
    await container.read(missingEnhancementsProvider.notifier).refresh();
    return container;
  }

  void Function(NavKey) keys(ProviderContainer c) =>
      c.read(shellControllerProvider.notifier).navigate;

  /// Settings › Library › Game configuration, then A.
  void openFromSettings(ProviderContainer c) {
    c.read(shellControllerProvider.notifier).openSettings();
    bool opensIt(RowDef row) => row.action == SettingsRowAction.openGameConfig;
    final category = kSettingsSchema.indexWhere((d) => d.rows.any(opensIt));
    c.read(settingsNavProvider.notifier)
      ..selectCategory(category)
      ..selectRow(kSettingsSchema[category].rows.indexWhere(opensIt));
    keys(c)(NavKey.a);
    expect(c.read(settingsNavProvider).subPage, isA<GameConfigSubPage>());
  }

  int selectItem(
    ProviderContainer c,
    bool Function(GameConfigItem item) predicate, {
    CatalogApplication? game,
  }) {
    final shell = c.read(shellControllerProvider.notifier);
    if (game == null) {
      openFromSettings(c);
    } else {
      shell.openGameConfig(game: game);
    }
    final row = c.read(gameConfigNavProvider.notifier).focusItem(predicate);
    expect(row, greaterThanOrEqualTo(0));
    return row;
  }

  test('globalOnly options appear only in Global mode', () {
    expect(fsr4Steam.globalOnly, isTrue);
    expect(makoSteam.globalOnly, isTrue);
    expect(makoFlatpak.globalOnly, isTrue);
    expect(makoLoad.globalOnly, isFalse);
    expect(makoOutput.globalOnly, isFalse);

    final globalOptions = allGameConfigItems(
      includeResetAll: false,
    ).whereType<GameConfigEnhancementItem>().map((i) => i.option).toList();
    final perGameOptions = allGameConfigItems(
      includeResetAll: true,
      gameSource: CatalogSourceKind.pcGame,
    ).whereType<GameConfigEnhancementItem>().map((i) => i.option).toList();

    expect(globalOptions, containsAll([fsr4Steam, makoSteam, makoFlatpak]));
    expect(perGameOptions, isNot(contains(fsr4Steam)));
    expect(perGameOptions, isNot(contains(makoSteam)));
    expect(perGameOptions, isNot(contains(makoFlatpak)));
    expect(perGameOptions, containsAll([fsr4Upgrade, makoLoad, makoOutput]));
  });

  test('+ explains the option in GameConfigPage, B closes help', () async {
    final c = await open();
    final row = selectItem(
      c,
      (item) => item is GameConfigEnhancementItem && item.option == makoOutput,
    );
    final press = keys(c);
    press(NavKey.plus);
    final help = c.read(modalProvider) as HelpBubbleState;
    expect(help.title, makoOutput.label);
    expect(help.note, contains('while playing'));
    press(NavKey.b);
    expect(c.read(modalProvider), isNull);
    expect(c.read(gameConfigNavProvider).rowIndex, row);
  });

  test(
    'missing system shows one compact status row in Global mode and hides in Per-game',
    () async {
      final c = await open(status: EnhancementStatus.notInstalled);
      final missing = c.read(missingEnhancementsProvider);
      expect(missing, {
        'fsr4': EnhancementStatus.unsupported,
        'mako': EnhancementStatus.notInstalled,
        'optiscaler': EnhancementStatus.unsupported,
      });

      final globalItems = allGameConfigItems(
        includeResetAll: false,
        missing: missing,
      );
      expect(globalItems.whereType<GameConfigEnhancementItem>(), isEmpty);
      expect(
        globalItems.whereType<GameConfigEnhancementStatusItem>().map(
          (s) => s.system.id,
        ),
        // The order of the page: OptiScaler, MAKO, then what follows them.
        ['optiscaler', 'mako', 'fsr4'],
      );

      final perGameItems = allGameConfigItems(
        includeResetAll: true,
        missing: missing,
        gameSource: CatalogSourceKind.pcGame,
      );
      expect(perGameItems.whereType<GameConfigEnhancementItem>(), isEmpty);
      expect(
        perGameItems.whereType<GameConfigEnhancementStatusItem>(),
        isEmpty,
      );

      selectItem(
        c,
        (item) =>
            item is GameConfigEnhancementStatusItem && item.system == mako,
      );
      keys(c)(NavKey.a);
      expect((c.read(modalProvider) as HelpBubbleState).note, mako.requirement);
    },
  );

  test('A flips a switch, Y pins/unpins in Global mode', () async {
    final c = await open(settings: const Settings(quickPins: []));
    selectItem(
      c,
      (item) => item is GameConfigEnhancementItem && item.option == makoLoad,
    );
    final press = keys(c);
    press(NavKey.a);
    await pumpEventQueue();
    final profiles = await c.read(perfProfilesProvider.future);
    expect(profiles.global.enhancements['mako'], 'on');

    press(NavKey.y);
    await pumpEventQueue();
    expect(c.read(settingsProvider).quickPins, ['mako']);
    press(NavKey.y);
    await pumpEventQueue();
    expect(c.read(settingsProvider).quickPins, isEmpty);
  });

  test('direct right/left adjusts list option without edit modal', () async {
    final c = await open();
    selectItem(
      c,
      (item) => item is GameConfigEnhancementItem && item.option == makoOutput,
    );
    keys(c)(NavKey.left);
    await pumpEventQueue();
    final profiles = await c.read(perfProfilesProvider.future);
    expect(profiles.global.enhancements['mako_output'], '144');
  });

  test(
    'Per-game hides enhancements for manual Linux utilities, shows them for manual Windows targets',
    () {
      final linuxUtility = allGameConfigItems(
        includeResetAll: true,
        gameSource: CatalogSourceKind.manual,
        gameLaunchSpec: const ApplicationLaunchSpec(
          executable: '/usr/bin/kodi',
        ),
      ).whereType<GameConfigEnhancementItem>().toList();
      expect(linuxUtility, isEmpty);

      final windowsExe = allGameConfigItems(
        includeResetAll: true,
        gameSource: CatalogSourceKind.manual,
        gameLaunchSpec: const ApplicationLaunchSpec(
          executable: 'umu-run',
          arguments: ['--flag', '/games/Prey.exe'],
        ),
      ).whereType<GameConfigEnhancementItem>().map((i) => i.option).toList();
      expect(windowsExe, containsAll([fsr4Upgrade, makoLoad]));
    },
  );

  test('Per-game hides FSR 4 on Flatpak and emulation sources', () {
    for (final source in [
      CatalogSourceKind.flatpak,
      CatalogSourceKind.emulation,
    ]) {
      final options = allGameConfigItems(
        includeResetAll: true,
        gameSource: source,
      ).whereType<GameConfigEnhancementItem>().map((i) => i.option).toList();
      expect(options, isNot(contains(fsr4Upgrade)));
      expect(options, contains(makoLoad));
    }
  });

  test('the quick menu offers an added option only where it acts', () async {
    final on = await open();
    expect(on.read(quickPinsProvider), const [QuickPin(makoOutput)]);

    final off = await open(settings: const Settings());
    expect(off.read(quickPinsProvider), isEmpty);
    final absent = await open(status: EnhancementStatus.notInstalled);
    expect(absent.read(quickPinsProvider), isEmpty);
    final unknown = await open(
      settings: const Settings(quickPins: ['gone', 'mako']),
    );
    expect(unknown.read(quickPinsProvider), const [QuickPin(makoLoad)]);

    final steam = await open();
    final game = _game(CatalogSourceKind.steam);
    await steam.read(enhancementSessionProvider).prepare(game);
    await steam.read(perfMenuProvider.notifier).load(appId: game.id);
    final row = quickRowViewProvider((
      const QuickPin(makoOutput),
      const AppStrings('en'),
    ));
    steam.listen(row, (_, _) {});
    await pumpEventQueue();
    expect(steam.read(quickPinsProvider), const [QuickPin(makoOutput)]);
    final view = steam.read(row);
    expect(view.reason, 'Off for Steam games');
  });

  test('the reason of one game is never shown for the next', () async {
    final c = await open();
    final perf = c.read(perfMenuProvider.notifier);
    final steam = _game(CatalogSourceKind.steam);
    await c.read(enhancementSessionProvider).prepare(steam);
    await perf.load(appId: steam.id);
    final blocked = <bool>[];
    final row = quickRowViewProvider((
      const QuickPin(makoOutput),
      const AppStrings('en'),
    ));
    c.listen(row, (_, view) => blocked.add(view.reason != null));
    expect(c.read(row).reason, isNull);
    await pumpEventQueue();
    expect(c.read(row).reason, isNotNull);

    blocked.clear();
    await perf.load(appId: 'local:other');
    await pumpEventQueue();
    expect(c.read(row).reason, isNull);
    expect(blocked, isNot(contains(true)));
  });

  test('what the machine lacks stays known while it is read again', () async {
    final c = await open(status: EnhancementStatus.notInstalled);
    final known = c.read(missingEnhancementsProvider);
    expect(known, contains('mako'));
    port.state = EnhancementStatus.detected;
    final reading = c.read(missingEnhancementsProvider.notifier).refresh();
    expect(c.read(missingEnhancementsProvider), known);
    await reading;
    expect(c.read(missingEnhancementsProvider), isNot(contains('mako')));
  });

  test('from the home the quick menu changes the default', () async {
    final c = await open();
    final press = keys(c);
    press(NavKey.quickMenu);
    await pumpEventQueue();
    expect(c.read(quickMenuProvider), const QuickPin(makoOutput));
    press(NavKey.right);
    await pumpEventQueue();
    final profiles = await c.read(perfProfilesProvider.future);
    expect(profiles.global.enhancements['mako_output'], 'x3');
    expect(profiles.apps, isEmpty);
  });

  test('in a game it changes that game, at once, and X resets it', () async {
    final c = await open();
    final game = _game(CatalogSourceKind.pcGame);
    await c.read(enhancementSessionProvider).prepare(game);
    final perf = c.read(perfMenuProvider.notifier);
    await perf.load(appId: game.id, appTitle: game.title);
    await perf.adjustOption(makoOutput, 1);

    expect(port.updates.last[makoOutput], 'x3');
    expect(c.read(perfMenuProvider).hasOverride, isTrue);
    const english = AppStrings('en');
    String? detail(EnhancementOption option) =>
        c.read(quickRowViewProvider((QuickPin(option), english))).detail;
    expect(detail(makoOutput), isNull);
    expect(detail(makoLoad), isNotNull);

    await perf.resetGame();
    expect(port.updates.last[makoOutput], 'x2');
    expect(c.read(quickEnhancementsProvider)[makoOutput], 'x2');

    port.broken = true;
    expect(
      perf.adjustOption(makoOutput, 1),
      throwsA(isA<EnhancementException>()),
    );
  });

  test('FSR 4 waits for the next start', () {
    expect(fsr4Upgrade.live, isFalse);
  });
}
