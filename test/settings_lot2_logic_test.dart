import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_network/launcher_network.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/power/models/sleep_timer_state.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_hints.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/providers/power_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/shared/editing/row_editor.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

void main() {
  group('SettingsNavNotifier moveTo & selectCategory', () {
    test('moveTo lands on a selectable row when indices have gaps', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final nav = container.read(settingsNavProvider.notifier);

      final controllers = kSettingsSchema.indexWhere(
        (c) => c.title == 'Controllers',
      );
      // Selectable rows without hardware capabilities: [1, 4, 5, 6].
      expect(nav.selectCategory(controllers), isTrue);
      expect(nav.intoContent(), isTrue);

      nav.moveTo(3);
      expect(container.read(settingsNavProvider).rowIndex, 1);

      nav.moveTo(4);
      expect(container.read(settingsNavProvider).rowIndex, 4);

      nav.moveTo(0);
      expect(container.read(settingsNavProvider).rowIndex, 1);

      nav.moveTo(99);
      expect(container.read(settingsNavProvider).rowIndex, 6);
    });

    test(
      'selectCategory resets game config scope, closes wifi help, and dismisses prompts',
      () async {
        final config = _MemoryConfig(
          LauncherConfig(
            settings: const Settings(language: 'en'),
            sections: const [
              MenuSection(
                name: 'Apps',
                entries: [MenuEntry(id: 'one', title: 'One', exec: 'one')],
              ),
            ],
          ),
        );
        final wifi = _FakeWifi([
          const WifiNetwork(
            ssid: 'Home',
            saved: true,
            link: ConnectionLink.connected,
          ),
        ]);
        final container = ProviderContainer(
          overrides: [
            configProvider.overrideWith(() => config),
            wifiPortProvider.overrideWithValue(wifi),
          ],
        );
        addTearDown(container.dispose);
        await container.read(configProvider.future);
        final sub = container.listen(wifiStateProvider, (_, _) {});
        addTearDown(sub.close);
        await pumpEventQueue();

        final nav = container.read(settingsNavProvider.notifier);
        final apps = kSettingsSchema.indexWhere((c) => c.listsApplications);
        final home = kSettingsSchema.indexWhere((c) => c.title == 'Home');
        final connections = kSettingsSchema.indexWhere(
          (c) => c.title == 'Connections',
        );

        // From an application's GameConfigSubPage.
        nav.selectCategory(apps);
        nav.intoContent();
        expect(nav.openApplicationProfile('one'), isTrue);
        expect(
          container.read(gameConfigNavProvider).mode,
          isA<PerGameConfig>(),
        );
        expect(nav.selectCategory(home), isTrue);
        expect(
          container.read(gameConfigNavProvider).mode,
          isA<GlobalGameConfig>(),
        );

        // From a WifiNetworkSubPage with help open and a removal prompt shown.
        nav.selectCategory(connections);
        nav.intoContent();
        expect(nav.openWifiNetwork('Home'), isTrue);
        container.read(wifiHelpOpenProvider.notifier).toggle();
        expect(container.read(wifiHelpOpenProvider), isTrue);
        container
            .read(modalProvider.notifier)
            .show(
              const RemoveConfirmState(
                RemoveTarget.wifiNetwork,
                'Home',
                name: 'Home',
              ),
            );
        expect(nav.selectCategory(home), isTrue);
        expect(container.read(wifiHelpOpenProvider), isFalse);
        expect(container.read(modalProvider), isNull);
      },
    );

    test('leaveSettings resets gameConfigNavProvider to global', () async {
      final config = _MemoryConfig(
        LauncherConfig(
          settings: const Settings(language: 'en'),
          sections: const [
            MenuSection(
              name: 'Apps',
              entries: [MenuEntry(id: 'one', title: 'One', exec: 'one')],
            ),
          ],
        ),
      );
      final input = ManualInputService();
      await input.start([]);
      addTearDown(input.dispose);
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(() => config),
          inputServiceProvider.overrideWithValue(input),
          appControllerProvider.overrideWithValue(null),
          compositorWarningProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);
      await container.read(configProvider.future);
      final shell = container.read(shellControllerProvider.notifier);

      shell.openSettings();
      final nav = container.read(settingsNavProvider.notifier);
      final apps = kSettingsSchema.indexWhere((c) => c.listsApplications);
      nav.selectCategory(apps);
      nav.intoContent();
      expect(nav.openApplicationProfile('one'), isTrue);
      expect(container.read(gameConfigNavProvider).mode, isA<PerGameConfig>());

      shell.leaveSettings();
      expect(
        container.read(gameConfigNavProvider).mode,
        isA<GlobalGameConfig>(),
      );
    });
  });

  group('saveEdit clamping & sleepTimer no-op', () {
    test(
      'confirming the current sleepTimer choice keeps the countdown',
      () async {
        final timer = _RecordingSleepTimer();
        final container = ProviderContainer(
          overrides: [sleepTimerProvider.overrideWith(() => timer)],
        );
        addTearDown(container.dispose);
        // Read once to attach the notifier.
        expect(container.read(sleepTimerProvider), isA<SleepTimerActive>());

        final sleepRow = kSettingsSchema
            .expand((c) => c.rows)
            .firstWhere((r) => r.machine == MachineSetting.sleepTimer);
        final index = sleepTimerMinutesChoices.indexOf(30);
        await container.read(settingsActionsProvider).saveEdit(sleepRow, index);
        expect(timer.calls, isEmpty);

        final nextIndex = sleepTimerMinutesChoices.indexOf(45);
        await container
            .read(settingsActionsProvider)
            .saveEdit(sleepRow, nextIndex);
        expect(timer.calls, [45]);
      },
    );

    test('clamps settings editor values before writing', () async {
      final config = _MemoryConfig(
        LauncherConfig(
          settings: const Settings(
            language: 'en',
            sound: SoundSettings(volume: 0.5),
          ),
          sections: const [],
        ),
      );
      final container = ProviderContainer(
        overrides: [configProvider.overrideWith(() => config)],
      );
      addTearDown(container.dispose);
      await container.read(configProvider.future);

      final volumeRow = kSettingsSchema
          .expand((c) => c.rows)
          .firstWhere((r) => r.label == 'Effect volume');
      await container.read(settingsActionsProvider).saveEdit(volumeRow, -20);
      expect(config.saved.single.sound.volume, 0.05);

      await container.read(settingsActionsProvider).saveEdit(volumeRow, 150);
      expect(config.saved.last.sound.volume, 1.0);
    });

    test('clamps machine brightness to its editor minimum of 5', () async {
      final quick = _RecordingQuickSettings(brightness: 0.5);
      final container = ProviderContainer(
        overrides: [quickSettingsPortProvider.overrideWithValue(quick)],
      );
      addTearDown(container.dispose);
      await container.read(quickSettingsProvider.notifier).load();

      final brightnessRow = kSettingsSchema
          .expand((c) => c.rows)
          .firstWhere((r) => r.machine == MachineSetting.brightness);
      await container.read(settingsActionsProvider).saveEdit(brightnessRow, 0);
      expect(quick.brightnesses, [0.05]);

      await container
          .read(settingsActionsProvider)
          .saveEdit(brightnessRow, 140);
      expect(quick.brightnesses, [0.05, 1.0]);
    });
  });

  group('editApplicationText', () {
    test(
      'trims before comparing against initial so whitespace does not save',
      () async {
        final config = _MemoryConfig(
          LauncherConfig(
            settings: const Settings(language: 'en'),
            sections: const [
              MenuSection(
                name: 'Apps',
                entries: [MenuEntry(id: 'one', title: 'One', exec: 'one')],
              ),
            ],
          ),
        );
        final container = ProviderContainer(
          overrides: [configProvider.overrideWith(() => config)],
        );
        addTearDown(container.dispose);
        await container.read(configProvider.future);

        final nameRow = kApplicationRows.firstWhere(
          (r) => r.field == ApplicationField.name,
        );
        final future = container
            .read(settingsActionsProvider)
            .editApplicationText('one', nameRow);
        await pumpEventQueue();
        container.read(textEntryProvider.notifier)
          ..edit((k) => k.insert('  '))
          ..submit();
        await future;

        expect(config.savedSections, 0);
        expect(container.read(toastProvider), isNull);
      },
    );

    test('distinguishes trailing backslash from unclosed quote', () async {
      final config = _MemoryConfig(
        LauncherConfig(
          settings: const Settings(language: 'en'),
          sections: const [
            MenuSection(
              name: 'Apps',
              entries: [MenuEntry(id: 'one', title: 'One', exec: 'one')],
            ),
          ],
        ),
      );
      final container = ProviderContainer(
        overrides: [configProvider.overrideWith(() => config)],
      );
      addTearDown(container.dispose);
      await container.read(configProvider.future);

      final argsRow = kApplicationRows.firstWhere(
        (r) => r.field == ApplicationField.arguments,
      );
      final future = container
          .read(settingsActionsProvider)
          .editApplicationText('one', argsRow);
      await pumpEventQueue();
      container.read(textEntryProvider.notifier)
        ..edit((k) => k.insert(r'foo\'))
        ..submit();
      await future;

      expect(
        container.read(toastProvider)?.message,
        'Nothing after the backslash: nothing was saved',
      );
      expect(
        const AppStrings(
          'fr',
        ).text('Nothing after the backslash: nothing was saved'),
        isNot('Nothing after the backslash: nothing was saved'),
      );
    });
  });

  group('settingsHints & RowEditor.largeStepLabel', () {
    test('NumberEditor uses stepLabel when provided', () {
      const editor = NumberEditor<int>(
        minimum: 10,
        maximum: 50,
        step: 5,
        format: _thresholdFormat,
        stepLabel: _percentFormat,
        read: _identity,
        apply: _replace,
      );
      const en = AppStrings('en');
      expect(editor.label(20, 20, en), '≤ 20 %');
      expect(editor.largeStepLabel(20, en), '10 %');
    });

    test('Eco threshold L/R hints omit <= prefix', () {
      final powerIndex = kSettingsSchema.indexWhere(
        (c) => c.title == 'Power & display',
      );
      final ecoRowIndex = kSettingsSchema[powerIndex].rows.indexWhere(
        (r) => r.label == 'Eco threshold',
      );
      final nav = SettingsNavState(
        categoryIndex: powerIndex,
        cursor: ContentCursor(ecoRowIndex, activity: const EditingValue(30)),
      );
      final hints = settingsHints(
        nav,
        const SettingsStructure(),
        const Settings(),
        const AppStrings('en'),
      );
      expect(hints, contains((button: 'L', label: '−10 %')));
      expect(hints, contains((button: 'R', label: '+10 %')));
    });

    test('switches and Guide button use Change for A hint', () {
      const en = AppStrings('en');
      final controllers = kSettingsSchema.indexWhere(
        (c) => c.title == 'Controllers',
      );
      final guideRow = kSettingsSchema[controllers].rows.indexWhere(
        (r) => r.action == SettingsRowAction.reassignGuide,
      );
      final guideHints = settingsHints(
        SettingsNavState(
          categoryIndex: controllers,
          cursor: ContentCursor(guideRow),
        ),
        const SettingsStructure(),
        const Settings(),
        en,
      );
      expect(guideHints, contains((button: 'A', label: 'Change')));

      final home = kSettingsSchema.indexWhere((c) => c.title == 'Home');
      final dateRow = kSettingsSchema[home].rows.indexWhere((r) => r.isSwitch);
      final switchHints = settingsHints(
        SettingsNavState(categoryIndex: home, cursor: ContentCursor(dateRow)),
        const SettingsStructure(),
        const Settings(),
        en,
      );
      expect(switchHints, contains((button: 'A', label: 'Change')));
    });
  });

  group('applicationKind word boundaries', () {
    ApplicationFilter kind(String title, String exec, [List<String>? args]) =>
        applicationKind(
          MenuEntry(id: 'x', title: title, exec: exec, args: args ?? []),
        );

    test('avoids substring false positives', () {
      expect(
        kind('Switch Launcher', '/opt/switch_launcher/switch_launcher'),
        ApplicationFilter.apps,
      );
      expect(kind('Complex', '/usr/bin/complex'), ApplicationFilter.apps);
      expect(kind('Games Demo', '/usr/bin/games-demo'), ApplicationFilter.apps);
    });

    test('still matches whole tokens and game folders', () {
      expect(
        kind('Itch', 'flatpak', ['run', 'org.itch.Itch']),
        ApplicationFilter.games,
      );
      expect(kind('ES-DE', '/opt/es-de/es-de'), ApplicationFilter.games);
      expect(
        kind('Plex', 'flatpak', ['run', 'tv.plex.PlexDesktop']),
        ApplicationFilter.media,
      );
      expect(
        kind('Celeste', '/home/user/Games/celeste'),
        ApplicationFilter.games,
      );
    });
  });

  test(
    'settingsViewProvider resolves activityStats titles from catalog',
    () async {
      final container = ProviderContainer(
        overrides: [
          playTimeStoreProvider.overrideWithValue(
            MemoryPlayTimeStore(const {'steam:1': Duration(hours: 4)}),
          ),
          launchHistoryStoreProvider.overrideWithValue(
            MemoryLaunchHistoryStore.records([
              LaunchRecord('steam:1', at: DateTime.utc(2026, 12, 20)),
            ]),
          ),
          catalogApplicationsProvider.overrideWithValue([
            const CatalogApplicationAdapter(
              namespace: 'steam',
              sourceId: '1',
              source: CatalogSource(kind: CatalogSourceKind.steam),
              title: 'Hades II',
              launchSpec: ApplicationLaunchSpec(executable: 'steam'),
            ),
          ]),
        ],
      );
      addTearDown(container.dispose);
      await container.read(playTimeProvider.future);
      await container.read(launchHistoryProvider.future);

      final stats = container.read(settingsViewProvider).activityStats;
      expect(stats.topGames.single.title, 'Hades II');
      expect(stats.recentLaunches.single.title, 'Hades II');
    },
  );

  test('touch on WifiNetworkSubPage flips switches on a single tap', () async {
    final wifi = _FakeWifi([
      const WifiNetwork(
        ssid: 'Home',
        saved: true,
        link: ConnectionLink.connected,
        bands: {WifiBand.ghz5, WifiBand.ghz6},
      ),
    ]);
    final input = ManualInputService();
    await input.start([]);
    addTearDown(input.dispose);
    final container = ProviderContainer(
      overrides: [
        wifiPortProvider.overrideWithValue(wifi),
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(null),
        compositorWarningProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);
    final wifiSub = container.listen(wifiStateProvider, (_, _) {});
    final pageSub = container.listen(wifiPageProvider('Home'), (_, _) {});
    addTearDown(wifiSub.close);
    addTearDown(pageSub.close);
    await pumpEventQueue();

    final shell = container.read(shellControllerProvider.notifier);
    shell.openSettings();
    final nav = container.read(settingsNavProvider.notifier);
    final connections = kSettingsSchema.indexWhere(
      (c) => c.title == 'Connections',
    );
    nav.selectCategory(connections);
    nav.intoContent();
    expect(nav.openWifiNetwork('Home'), isTrue);

    final items = container.read(wifiPageProvider('Home'))!.items;
    final bandIndex = items.indexOf(WifiPageItem.band);
    final staysIndex = items.indexOf(WifiPageItem.stays);
    final autoIndex = items.indexOf(WifiPageItem.autoConnect);

    // Non-switch row only selects on first tap.
    shell.touch(TouchItem(TouchArea.settingsRow, bandIndex));
    await pumpEventQueue();
    expect(container.read(settingsNavProvider).rowIndex, bandIndex);
    expect(container.read(modalProvider), isNull);

    // Switch rows flip immediately on first tap.
    shell.touch(TouchItem(TouchArea.settingsRow, staysIndex));
    await pumpEventQueue();
    expect(wifi.calls, contains('stays Home true'));

    shell.touch(TouchItem(TouchArea.settingsRow, autoIndex));
    await pumpEventQueue();
    expect(wifi.calls, contains('auto Home false'));
  });
}

String _thresholdFormat(int value, AppStrings strings) => '≤ $value %';
String _percentFormat(int value, AppStrings strings) => '$value %';
int _identity(int value) => value;
int _replace(int _, int value) => value;

class _MemoryConfig extends ConfigNotifier {
  _MemoryConfig(this.current);

  LauncherConfig current;
  final saved = <Settings>[];
  int savedSections = 0;

  @override
  Future<LauncherConfig> build() async => current;

  @override
  Future<void> saveSettings(Settings settings) async {
    saved.add(settings);
    current = LauncherConfig(settings: settings, sections: current.sections);
    state = AsyncData(current);
  }

  @override
  Future<void> saveSections(
    List<MenuSection> Function(List<MenuSection> sections) change, {
    Settings Function(Settings settings)? changeSettings,
  }) async {
    savedSections++;
    final nextSections = change(current.sections);
    final nextSettings =
        changeSettings?.call(current.settings) ?? current.settings;
    current = LauncherConfig(settings: nextSettings, sections: nextSections);
    state = AsyncData(current);
  }
}

class _RecordingSleepTimer extends SleepTimerNotifier {
  final calls = <int>[];

  @override
  SleepTimerState build() => SleepTimerActive(
    endsAt: DateTime.utc(2026, 12, 30, 18),
    total: const Duration(minutes: 30),
    remaining: const Duration(minutes: 12),
  );

  @override
  void setMinutes(int minutes) => calls.add(minutes);
}

class _RecordingQuickSettings extends UnsupportedQuickSettings {
  _RecordingQuickSettings({required this.brightness});

  double brightness;
  final brightnesses = <double>[];

  @override
  Future<QuickSettings> read() async =>
      QuickSettings(brightness: brightness, volume: 0.5);

  @override
  Future<void> setBrightness(double value) async {
    brightness = value;
    brightnesses.add(value);
  }
}

class _FakeWifi implements WifiPort {
  _FakeWifi(List<WifiNetwork> initial) : _state = WifiReady(initial);

  final WifiState _state;
  final calls = <String>[];

  @override
  Stream<WifiState> watch() => Stream.value(_state);

  @override
  Stream<WifiDetails> watchDetails(String ssid) =>
      Stream.value(const WifiDetails());

  @override
  Future<void> scan() async => calls.add('scan');

  @override
  Future<void> connect(String ssid, {String? password}) async =>
      calls.add('connect $ssid');

  @override
  Future<void> disconnect(String ssid) async => calls.add('disconnect $ssid');

  @override
  Future<void> forget(String ssid) async => calls.add('forget $ssid');

  @override
  Future<void> setBand(String ssid, WifiBand band) async =>
      calls.add('band $ssid ${band.name}');

  @override
  Future<void> setStays(String ssid, {required bool stays}) async =>
      calls.add('stays $ssid $stays');

  @override
  Future<void> setAutoConnect(String ssid, {required bool on}) async =>
      calls.add('auto $ssid $on');

  @override
  Future<void> reconnect(String ssid) async => calls.add('reconnect $ssid');

  @override
  Future<void> dispose() async {}
}
