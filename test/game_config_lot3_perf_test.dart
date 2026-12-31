import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/config/launcher_config.dart';
import 'package:switch_launcher/src/config/settings.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_machine.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_values.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';

class _FakeConfig extends ConfigNotifier {
  _FakeConfig(this._initial);
  final Settings _initial;

  @override
  Future<LauncherConfig> build() async =>
      LauncherConfig(settings: _initial, sections: const []);
}

class _FakeQuickSettings extends QuickSettingsNotifier {
  _FakeQuickSettings(this._initial);
  final QuickSettings _initial;

  @override
  QuickSettings build() => _initial;

  void emit(QuickSettings next) => state = next;
}

class _FakeControllerProfilePort implements ControllerProfilePort {
  const _FakeControllerProfilePort();

  @override
  bool get isSupported => true;

  @override
  GyroFallbackCapabilities get gyroCapabilities =>
      const GyroFallbackCapabilities();

  @override
  Future<void> setTargetGamepad(GamepadTarget target) async {}

  @override
  Future<void> setPaddleMappings(Map<String, String> mappings) async {}

  @override
  Future<void> setGyroConfig(GyroConfig config) async {}

  @override
  Future<void> setKeyboardNav(bool enabled) async {}
}

CatalogApplicationAdapter _game({
  String sourceId = '1',
  String title = 'Test Game',
  String executable = '/bin/game',
}) => CatalogApplicationAdapter(
  namespace: 'steam',
  sourceId: sourceId,
  title: title,
  source: const CatalogSource(kind: CatalogSourceKind.steam),
  launchSpec: ApplicationLaunchSpec(executable: executable),
);

void main() {
  group('quickSettingsProvider slice filtering', () {
    test('changing volume, brightness or volumeMuted does not rebuild '
        'gameConfigMachineProvider or gameConfigValuesProvider', () async {
      const initialQuick = QuickSettings(
        brightness: 0.5,
        volume: 0.4,
        profiles: ['low-power', 'balanced', 'custom'],
        profile: 'custom',
        tdp: TdpRange(min: 5, max: 30, current: 15),
        cpuBoost: true,
        smtEnabled: true,
      );
      final quickNotifier = _FakeQuickSettings(initialQuick);
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(() => _FakeConfig(const Settings())),
          quickSettingsProvider.overrideWith(() => quickNotifier),
          controllerProfilePortProvider.overrideWithValue(
            const _FakeControllerProfilePort(),
          ),
          enhancementPortsProvider.overrideWithValue(const []),
        ],
      );
      addTearDown(container.dispose);

      var machineNotifications = 0;
      var valuesNotifications = 0;
      container
        ..listen<GameConfigMachine>(
          gameConfigMachineProvider,
          (_, _) => machineNotifications++,
          fireImmediately: true,
        )
        ..listen<GameConfigValues>(
          gameConfigValuesProvider,
          (_, _) => valuesNotifications++,
          fireImmediately: true,
        );

      expect(machineNotifications, 1);
      expect(valuesNotifications, 1);

      quickNotifier.emit(initialQuick.copyWith(volume: 0.8));
      quickNotifier.emit(initialQuick.copyWith(brightness: 0.9));
      quickNotifier.emit(initialQuick.copyWith(volumeMuted: true));
      await container.pump();

      expect(machineNotifications, 1);
      expect(valuesNotifications, 1);

      // Changing a performance field must still propagate.
      quickNotifier.emit(initialQuick.copyWith(cpuBoost: false));
      await container.pump();
      expect(machineNotifications, 2);
      expect(valuesNotifications, 2);
      expect(container.read(gameConfigMachineProvider).quick.cpuBoost, false);
    });
  });

  group('Value equality on GameConfigValues and GameConfigItem', () {
    test('GameConfigValues compares collections and strings by value', () {
      GameConfigValues make({
        CatalogApplication? game,
        Map<String, EnhancementStatus>? missing,
        Map<String, String>? obstacles,
        List<String>? pins,
        String language = 'en',
        List<String>? eppOptions,
      }) => GameConfigValues(
        game: game,
        perf: PerfProfiles.empty,
        controllers: ControllerProfiles.empty,
        globalTarget: GamepadTarget.xb360,
        gyroCapabilities: const GyroFallbackCapabilities(),
        missing: missing ?? {mako.id: EnhancementStatus.notInstalled},
        obstacles: obstacles ?? {'mako_load': 'Unsupported'},
        machine: GameConfigMachine(
          eppOptions: eppOptions ?? ['power', 'performance'],
        ),
        hdr: const ToggleReady(on: true),
        pins: pins ?? ['mako_load'],
        strings: AppStrings(language),
      );

      final a = make();
      final b = make(
        missing: {mako.id: EnhancementStatus.notInstalled},
        obstacles: {'mako_load': 'Unsupported'},
        pins: ['mako_load'],
        eppOptions: ['power', 'performance'],
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));

      expect(make(pins: ['other']), isNot(equals(a)));
      expect(make(obstacles: {'mako_load': 'Different'}), isNot(equals(a)));
      expect(
        make(missing: {optiscaler.id: EnhancementStatus.notSetUp}),
        isNot(equals(a)),
      );
      expect(make(language: 'fr'), isNot(equals(a)));
      expect(make(game: _game()), isNot(equals(a)));
    });

    test('GameConfigItem subclasses implement value equality & hashCode', () {
      final perfA = GameConfigPerfItem(
        field: PerfField.tdpWatts,
        section: 'Power',
        description: 'Watts',
      );
      final perfB = GameConfigPerfItem(
        field: PerfField.tdpWatts,
        section: 'Power',
        description: 'Watts',
      );
      final perfDiff = GameConfigPerfItem(
        field: PerfField.tdpWatts,
        section: 'Other',
        description: 'Watts',
      );
      expect(perfA, equals(perfB));
      expect(perfA.hashCode, equals(perfB.hashCode));
      expect(perfA, isNot(equals(perfDiff)));

      final enhA = GameConfigEnhancementItem(
        option: makoOutput,
        section: 'MAKO',
      );
      final enhB = GameConfigEnhancementItem(
        option: makoOutput,
        section: 'MAKO',
      );
      expect(enhA, equals(enhB));
      expect(enhA.hashCode, equals(enhB.hashCode));
      expect(
        enhA,
        isNot(
          equals(
            GameConfigEnhancementItem(
              option: optiscalerUpscaler,
              section: 'MAKO',
            ),
          ),
        ),
      );

      final statusA = GameConfigEnhancementStatusItem(
        system: mako,
        status: EnhancementStatus.notInstalled,
        section: 'MAKO',
      );
      final statusB = GameConfigEnhancementStatusItem(
        system: mako,
        status: EnhancementStatus.notInstalled,
        section: 'MAKO',
      );
      expect(statusA, equals(statusB));
      expect(statusA.hashCode, equals(statusB.hashCode));
      expect(
        statusA,
        isNot(
          equals(
            GameConfigEnhancementStatusItem(
              system: mako,
              status: EnhancementStatus.notSetUp,
              section: 'MAKO',
            ),
          ),
        ),
      );

      final paddleA = GameConfigPaddleItem(
        paddle: 'LeftPaddle1',
        section: 'Paddles',
      );
      final paddleB = GameConfigPaddleItem(
        paddle: 'LeftPaddle1',
        section: 'Paddles',
      );
      expect(paddleA, equals(paddleB));
      expect(paddleA.hashCode, equals(paddleB.hashCode));
      expect(
        paddleA,
        isNot(
          equals(
            GameConfigPaddleItem(paddle: 'RightPaddle1', section: 'Paddles'),
          ),
        ),
      );

      final entryA = GameConfigOverrideEntry(
        category: GameConfigCategory.performance,
        label: 'TDP',
        valueText: '15 W',
        globalText: 'Auto',
        icon: LucideIcons.gauge,
        target: GameConfigPerfItem(field: PerfField.tdpWatts),
      );
      final entryB = GameConfigOverrideEntry(
        category: GameConfigCategory.performance,
        label: 'TDP',
        valueText: '15 W',
        globalText: 'Auto',
        icon: LucideIcons.gauge,
        target: GameConfigPerfItem(field: PerfField.tdpWatts),
      );
      final overrideA = GameConfigOverrideItem(entryA);
      final overrideB = GameConfigOverrideItem(entryB);
      expect(overrideA, equals(overrideB));
      expect(overrideA.hashCode, equals(overrideB.hashCode));
      expect(
        overrideA,
        isNot(
          equals(
            GameConfigOverrideItem(
              GameConfigOverrideEntry(
                category: GameConfigCategory.performance,
                label: 'TDP',
                valueText: '20 W',
                globalText: 'Auto',
                icon: LucideIcons.gauge,
                target: GameConfigPerfItem(field: PerfField.tdpWatts),
              ),
            ),
          ),
        ),
      );

      // Const item subclasses stay equal by value.
      expect(
        const GameConfigGpuManualItem(section: 'CPU and GPU'),
        equals(const GameConfigGpuManualItem(section: 'CPU and GPU')),
      );
      expect(
        const GameConfigGpuManualItem(section: 'A'),
        isNot(equals(const GameConfigGpuManualItem(section: 'B'))),
      );
      expect(
        const GameConfigVramManualItem(),
        equals(const GameConfigVramManualItem()),
      );
      expect(const GameConfigHdrItem(), equals(const GameConfigHdrItem()));
      expect(
        const GameConfigResetAllItem(),
        equals(const GameConfigResetAllItem()),
      );
      expect(
        const GameConfigControllerTargetItem(),
        equals(const GameConfigControllerTargetItem()),
      );
      expect(
        const GameConfigKeyboardNavItem(),
        equals(const GameConfigKeyboardNavItem()),
      );
      expect(
        const GameConfigGyroModeItem(),
        equals(const GameConfigGyroModeItem()),
      );
      expect(
        const GameConfigGyroModeItem(description: 'A'),
        isNot(equals(const GameConfigGyroModeItem(description: 'B'))),
      );
      expect(
        const GameConfigGyroActivationItem(),
        equals(const GameConfigGyroActivationItem()),
      );
      expect(
        const GameConfigGyroSensitivityItem(),
        equals(const GameConfigGyroSensitivityItem()),
      );
      expect(
        const GameConfigGyroInvertYItem(),
        equals(const GameConfigGyroInvertYItem()),
      );
    });
  });

  group('PerGameConfig equality', () {
    test('distinguishes title and launchSpec updates for the same game id', () {
      final original = _game(title: 'Alpha', executable: '/bin/alpha');
      final same = _game(title: 'Alpha', executable: '/bin/alpha');
      final renamed = _game(
        title: 'Alpha Remastered',
        executable: '/bin/alpha',
      );
      final relaunched = _game(title: 'Alpha', executable: '/bin/alpha-new');

      expect(PerGameConfig(original), equals(PerGameConfig(same)));
      expect(
        PerGameConfig(original).hashCode,
        equals(PerGameConfig(same).hashCode),
      );
      expect(PerGameConfig(original), isNot(equals(PerGameConfig(renamed))));
      expect(PerGameConfig(original), isNot(equals(PerGameConfig(relaunched))));
    });
  });

  group('ValueList returns in gameConfigNavProvider & schema', () {
    test('categories and category items are ValueList and compare equal', () {
      final catsA = buildGameConfigCategories(
        includeResetAll: true,
        includeControllerProfile: true,
      );
      final catsB = buildGameConfigCategories(
        includeResetAll: true,
        includeControllerProfile: true,
      );
      expect(catsA, isA<ValueList<GameConfigCategory>>());
      expect(catsA, equals(catsB));
      expect(catsA.hashCode, equals(catsB.hashCode));

      final itemsA = buildGameConfigCategoryItems(
        GameConfigCategory.performance,
        includeResetAll: false,
        gpuManual: false,
      );
      final itemsB = buildGameConfigCategoryItems(
        GameConfigCategory.performance,
        includeResetAll: false,
        gpuManual: false,
      );
      expect(itemsA, isA<ValueList<GameConfigItem>>());
      expect(itemsA, equals(itemsB));
      expect(itemsA.hashCode, equals(itemsB.hashCode));

      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(() => _FakeConfig(const Settings())),
          controllerProfilePortProvider.overrideWithValue(
            const _FakeControllerProfilePort(),
          ),
          enhancementPortsProvider.overrideWithValue(const []),
        ],
      );
      addTearDown(container.dispose);

      final providerCats = container.read(gameConfigCategoriesProvider);
      final providerItems = container.read(gameConfigCategoryItemsProvider);
      expect(providerCats, isA<ValueList<GameConfigCategory>>());
      expect(providerItems, isA<ValueList<GameConfigItem>>());
      expect(providerItems, equals(itemsA));
    });
  });
}
