import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_network/launcher_network.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/app_source_port.dart';
import 'package:switch_launcher/src/features/catalog/application/app_sources_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/energy/application/energy_log.dart';
import 'package:switch_launcher/src/features/energy/models/game_energy.dart';
import 'package:switch_launcher/src/features/games/application/games_provider.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/features/settings/application/library_summary_provider.dart';
import 'package:switch_launcher/src/features/settings/application/settings_hints.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';

class _FixedPerfMenu extends PerfMenuNotifier {
  @override
  PerfMenuState build() => const PerfMenuState(
    display: DisplayPerfState(refreshRate: 60, screenRates: [144, 60, 120]),
  );
}

class _FixedNetworkStatus extends NetworkStatusNotifier {
  @override
  NetworkStatus build() => const NetworkOffline();

  void emit(NetworkStatus status) => state = status;
}

class _FixedEnergyLog extends EnergyLogNotifier {
  _FixedEnergyLog(this._value);

  final Map<String, GameEnergy> _value;

  @override
  Future<Map<String, GameEnergy>> build() async => _value;
}

class _FixedPlayTime extends PlayTimeNotifier {
  _FixedPlayTime(this._value);

  final Map<String, Duration> _value;

  @override
  Future<Map<String, Duration>> build() async => _value;
}

class _FixedLaunchHistory extends LaunchHistoryNotifier {
  _FixedLaunchHistory(this._value);

  final List<LaunchRecord> _value;

  @override
  Future<List<LaunchRecord>> build() async => _value;
}

void main() {
  group('LibrarySummary', () {
    test('librarySummaryProvider exposes unmodifiable collections', () async {
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWithValue(
            const Settings(sources: SourcesSettings(gameFolders: ['/games'])),
          ),
          appSourceTilesProvider(CatalogSourceKind.steam).overrideWith(
            (_) async => [
              (
                application: const SourceApplication(
                  sourceId: '1',
                  title: 'Half-Life',
                  launchSpec: ApplicationLaunchSpec(executable: '/bin/true'),
                ),
                artwork: null,
              ),
            ],
          ),
          gameExecutablesProvider.overrideWith(
            (_) async => const [
              GameExecutable(path: '/games/celeste/Celeste', title: 'Celeste'),
            ],
          ),
        ],
      );
      addTearDown(container.dispose);

      container.listen(librarySummaryProvider, (_, _) {});
      await container.read(
        appSourceTilesProvider(CatalogSourceKind.steam).future,
      );
      await container.read(gameExecutablesProvider.future);
      await Future<void>.delayed(Duration.zero);

      final summary = container.read(librarySummaryProvider);
      expect(summary.sources[CatalogSourceKind.steam], ['Half-Life']);
      expect(summary.folderGames, {'/games': 1});

      expect(
        () => summary.sources[CatalogSourceKind.flatpak] = const [],
        throwsUnsupportedError,
      );
      expect(
        () => summary.sources[CatalogSourceKind.steam]!.add('Other'),
        throwsUnsupportedError,
      );
      expect(() => summary.folderGames['/other'] = 2, throwsUnsupportedError);
    });

    test('hashCode distinguishes equal-length maps with different entries', () {
      const a = LibrarySummary(folderGames: {'/a': 1, '/b': 2}, localGames: 3);
      const b = LibrarySummary(folderGames: {'/a': 2, '/b': 1}, localGames: 3);
      expect(a, isNot(b));
      expect(a.hashCode, isNot(b.hashCode));

      const s1 = LibrarySummary(
        sources: {
          CatalogSourceKind.steam: ['Alpha'],
        },
      );
      const s2 = LibrarySummary(
        sources: {
          CatalogSourceKind.steam: ['Beta'],
        },
      );
      expect(s1, isNot(s2));
      expect(s1.hashCode, isNot(s2.hashCode));
    });

    test('skips errored appSourceTilesProvider cleanly', () async {
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWithValue(const Settings()),
          appSourceTilesProvider(
            CatalogSourceKind.steam,
          ).overrideWith((_) async => throw StateError('boom')),
          gameExecutablesProvider.overrideWith((_) async => const []),
        ],
      );
      addTearDown(container.dispose);

      container.listen(librarySummaryProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);

      final summary = container.read(librarySummaryProvider);
      expect(summary.sources, isEmpty);
    });
  });

  group('SettingsNavState companion equality', () {
    test('non-const instances equal const instances', () {
      // ignore: prefer_const_constructors
      final browsing = Browsing();
      // ignore: prefer_const_constructors
      final learning = LearningButton();
      // ignore: prefer_const_constructors
      final sidebar = SidebarCursor();

      expect(browsing, const Browsing());
      expect(browsing.hashCode, const Browsing().hashCode);
      expect(learning, const LearningButton());
      expect(learning.hashCode, const LearningButton().hashCode);
      expect(sidebar, const SidebarCursor());
      expect(sidebar.hashCode, const SidebarCursor().hashCode);
      expect(browsing, isNot(equals(learning)));
    });
  });

  group('MachineValues.screenRates immutability', () {
    test(
      'screenRates returned by settingsViewProvider is sorted and unmodifiable',
      () {
        final container = ProviderContainer(
          overrides: [perfMenuProvider.overrideWith(_FixedPerfMenu.new)],
        );
        addTearDown(container.dispose);

        final rates = container.read(settingsViewProvider).machine.screenRates;
        expect(rates, [60, 120, 144]);
        expect(() => rates.add(90), throwsUnsupportedError);
      },
    );
  });

  group('settingsHints bounds safety', () {
    test('out-of-range rowIndex on ApplicationSubPage does not throw', () {
      final hints = settingsHints(
        const SettingsNavState(
          cursor: ContentCursor(999, subPage: ApplicationSubPage('app-1', 0)),
        ),
        const SettingsStructure(
          applications: [
            MenuEntry(id: 'app-1', title: 'Test', exec: '/bin/true'),
          ],
        ),
        const Settings(),
        const AppStrings('en'),
      );
      expect(hints.any((h) => h.button == 'B'), isTrue);
    });
  });

  group('settingsViewProvider derived summary isolation', () {
    test(
      'activityStats and energyForecast stay identical on unrelated network ticks',
      () async {
        final network = _FixedNetworkStatus();
        final container = ProviderContainer(
          overrides: [
            networkStatusProvider.overrideWith(() => network),
            energyLogProvider.overrideWith(
              () => _FixedEnergyLog({
                'game:1': GameEnergy({
                  const EnergyKey(tdpWatts: 15, fpsLimit: 60):
                      const PowerAverage(minutes: 10, watts: 18),
                }),
              }),
            ),
            playTimeProvider.overrideWith(
              () => _FixedPlayTime({'game:1': const Duration(minutes: 45)}),
            ),
            launchHistoryProvider.overrideWith(
              () => _FixedLaunchHistory([
                LaunchRecord('game:1', at: DateTime.utc(2026)),
              ]),
            ),
          ],
        );
        addTearDown(container.dispose);

        container.listen(settingsViewProvider, (_, _) {});
        await container.read(energyLogProvider.future);
        await container.read(playTimeProvider.future);
        await container.read(launchHistoryProvider.future);
        await Future<void>.delayed(Duration.zero);

        final before = container.read(settingsViewProvider);
        expect(before.activityStats.totalPlayTime, const Duration(minutes: 45));
        expect(before.energyForecast.wattsAt(15), 18);

        network.emit(const NetworkWired(address: '192.168.1.42'));
        await Future<void>.delayed(Duration.zero);

        final after = container.read(settingsViewProvider);
        expect(after.address, '192.168.1.42');
        expect(identical(after.activityStats, before.activityStats), isTrue);
        expect(identical(after.energyForecast, before.energyForecast), isTrue);
      },
    );
  });
}
