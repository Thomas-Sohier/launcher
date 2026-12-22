// Settings › Graphics and the options added to the quick menu, driven by keys.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/fsr4.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_values.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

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
    await container.read(missingEnhancementsProvider.notifier).refresh();
    return container;
  }

  void Function(NavKey) keys(ProviderContainer c) =>
      c.read(shellControllerProvider.notifier).navigate;

  void goTo(ProviderContainer c, bool Function(RowDef row) test) {
    c.read(shellControllerProvider.notifier).openSettings();
    final category = kSettingsSchema.indexWhere((x) => x.title == 'Graphics');
    final row = kSettingsSchema[category].rows.indexWhere(test);
    final nav = c.read(settingsNavProvider.notifier)
      ..selectCategory(category)
      ..intoContent()
      ..moveTo(row);
    expect(nav, isNotNull);
    expect(c.read(settingsNavProvider).rowIndex, row);
  }

  test('Y explains the option, B goes back to the row', () async {
    final c = await open();
    goTo(c, (row) => row.option == makoOutput);
    final row = c.read(settingsNavProvider).rowIndex;
    final press = keys(c);
    press(NavKey.y);
    final help = c.read(modalProvider) as HelpBubbleState;
    expect(help.title, makoOutput.label);
    expect(help.note, contains('while playing'));
    press(NavKey.down);
    expect(c.read(modalProvider), help);
    press(NavKey.b);
    expect(c.read(modalProvider), isNull);
    expect(c.read(settingsNavProvider).rowIndex, row);
  });

  test('a missing system keeps its first row, which says why', () async {
    final c = await open(status: EnhancementStatus.notInstalled);
    final graphics = kSettingsSchema.firstWhere((x) => x.title == 'Graphics');
    final missing = c.read(missingEnhancementsProvider);
    expect(missing, {
      'fsr4': EnhancementStatus.unsupported,
      'mako': EnhancementStatus.notInstalled,
    });
    expect(
      graphics
          .selectableRowIndexesFor(const Settings(), missing: missing)
          .map((i) => graphics.rows[i].opensHelp(missing)),
      [true, true],
    );
    goTo(c, (row) => row.system == mako && row.option == null);
    keys(c)(NavKey.a);
    expect((c.read(modalProvider) as HelpBubbleState).note, mako.requirement);
  });

  test('A flips a switch, X adds the option to the quick menu', () async {
    final c = await open(settings: const Settings(quickPins: []));
    goTo(c, (row) => row.option == makoLoad);
    final press = keys(c);
    press(NavKey.a);
    await pumpEventQueue();
    expect(c.read(settingsProvider).enhancements, {'mako': 'on'});
    press(NavKey.x);
    await pumpEventQueue();
    expect(c.read(settingsProvider).quickPins, ['mako']);
    press(NavKey.x);
    await pumpEventQueue();
    expect(c.read(settingsProvider).quickPins, isEmpty);
  });

  test('a list is edited like any other setting', () async {
    final c = await open();
    goTo(c, (row) => row.option == makoOutput);
    final press = keys(c);
    press(NavKey.a);
    press(NavKey.left);
    press(NavKey.a);
    await pumpEventQueue();
    expect(c.read(settingsProvider).enhancements['mako_output'], '144');
  });

  test('the quick menu offers an added option only where it acts', () async {
    final on = await open();
    expect(on.read(quickPinsProvider), const [QuickPin(makoOutput)]);

    final off = await open(settings: const Settings());
    expect(off.read(quickPinsProvider), isEmpty);
    final absent = await open(status: EnhancementStatus.notInstalled);
    expect(absent.read(quickPinsProvider), isEmpty);
    // A key from another version is ignored.
    final unknown = await open(
      settings: const Settings(quickPins: ['gone', 'mako']),
    );
    expect(unknown.read(quickPinsProvider), const [QuickPin(makoLoad)]);

    final steam = await open();
    final game = _game(CatalogSourceKind.steam);
    await steam.read(enhancementSessionProvider).prepare(game);
    await steam.read(perfMenuProvider.notifier).load(appId: game.id);
    // It stays, dimmed, and says why.
    final row = quickRowViewProvider((
      const QuickPin(makoOutput),
      const AppStrings('en'),
    ));
    steam.listen(row, (_, _) {});
    await pumpEventQueue();
    expect(steam.read(quickPinsProvider), const [QuickPin(makoOutput)]);
    final view = steam.read(row);
    expect(view.blocked, isTrue);
    expect(view.detail, 'Off for Steam games');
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
    c.listen(row, (_, view) => blocked.add(view.blocked));
    // Not looked up yet.
    expect(c.read(row).blocked, isFalse);
    await pumpEventQueue();
    expect(c.read(row).blocked, isTrue);

    blocked.clear();
    await perf.load(appId: 'local:other');
    await pumpEventQueue();
    expect(c.read(row).blocked, isFalse);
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

  test('a missing part shows its status, A explains it', () async {
    final c = await open(
      settings: const Settings(
        enhancements: {'mako': 'on'},
        quickPins: ['mako_flatpak'],
      ),
      flatpak: EnhancementStatus.notInstalled,
    );
    expect(c.read(missingEnhancementsProvider), {
      'fsr4': EnhancementStatus.unsupported,
      'mako_flatpak': EnhancementStatus.notInstalled,
    });
    goTo(c, (row) => row.option == makoFlatpak);
    final press = keys(c);
    press(NavKey.x);
    press(NavKey.a);
    await pumpEventQueue();
    expect(
      (c.read(modalProvider) as HelpBubbleState).note,
      makoFlatpak.requirement,
    );
    expect(c.read(settingsProvider).enhancements, {'mako': 'on'});
    expect(c.read(settingsProvider).quickPins, ['mako_flatpak']);
    expect(c.read(quickPinsProvider), isEmpty);
  });

  test('from the home the quick menu changes the default', () async {
    final c = await open();
    final press = keys(c);
    press(NavKey.quickMenu);
    await pumpEventQueue();
    expect(c.read(quickMenuProvider), const QuickPin(makoOutput));
    press(NavKey.right);
    await pumpEventQueue();
    expect(c.read(settingsProvider).enhancements['mako_output'], 'x3');
    expect((await c.read(perfProfilesProvider.future)).apps, isEmpty);
  });

  test('in a game it changes that game, at once, and X resets it', () async {
    final c = await open();
    final game = _game(CatalogSourceKind.local);
    await c.read(enhancementSessionProvider).prepare(game);
    final perf = c.read(perfMenuProvider.notifier);
    await perf.load(appId: game.id, appTitle: game.title);
    await perf.adjustOption(makoOutput, 1);

    expect(c.read(settingsProvider).enhancements, {'mako': 'on'});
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
