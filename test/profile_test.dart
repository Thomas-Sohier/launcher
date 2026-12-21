import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_battery_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/games/application/game_folders_panel_provider.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';
import 'package:switch_launcher/src/features/games/models/game_folders_panel.dart';
import 'package:switch_launcher/src/features/profile/models/profile_avatar.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/models/settings_row_action.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

class _FixedBatteries implements ControllerBatteryPort {
  const _FixedBatteries(this.value);
  final List<ControllerBattery> value;
  @override
  Stream<List<ControllerBattery>> watch() => Stream.value(value);
}

/// In-memory file system: folders and the pictures they hold.
class _FakeLibrary implements GameLibraryPort {
  @override
  Future<List<String>> applicationRoots() async => const [];

  _FakeLibrary({this.pictures = const {}});

  final Map<String, List<String>> pictures;

  static const _tree = {
    '/home/kiosk': ['/home/kiosk/Photos'],
    '/home/kiosk/Photos': <String>[],
  };

  @override
  Future<List<String>> roots() async => ['/home/kiosk'];

  @override
  Future<List<String>> subfolders(String folder, {bool hidden = false}) async =>
      _tree[folder] ?? [];

  @override
  Future<List<String>> images(String folder) async =>
      pictures[folder] ?? const [];

  @override
  Future<List<String>> applications(String folder) async => const [];

  @override
  Future<List<GameExecutable>> scan(List<String> folders) async => const [];

  @override
  ApplicationLaunchSpec launchSpec(GameExecutable game) =>
      ApplicationLaunchSpec(executable: game.path);

  @override
  Future<GameArtwork?> artwork(GameExecutable game) async => null;

  @override
  String get windowsGamesLabel => 'wine';
}

class _Config extends ConfigNotifier {
  _Config(this.settings);

  final Settings settings;

  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: settings,
    sections: const [
      MenuSection(
        name: 'Apps',
        entries: [MenuEntry(id: 'kodi', title: 'Kodi', exec: 'kodi')],
      ),
    ],
  );
}

const _colours = ['Coral', 'Amber', 'Green', 'Blue', 'Violet', 'Pink'];

/// Saving writes `config.toml` for real: wait for the write to land.
Future<void> _saved(bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  await pumpEventQueue();
}

Future<ProviderContainer> _container(
  Settings settings, {
  List<Override> overrides = const [],
  GameLibraryPort? library,
}) async {
  final dir = Directory.systemTemp.createTempSync('profile_test');
  addTearDown(() => dir.deleteSync(recursive: true));
  final container = ProviderContainer(
    overrides: [
      configLoaderProvider.overrideWithValue(
        ConfigLoader(explicitPath: '${dir.path}/config.toml'),
      ),
      configProvider.overrideWith(() => _Config(settings)),
      gameLibraryPortProvider.overrideWithValue(library ?? _FakeLibrary()),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  await container.read(configProvider.future);
  return container;
}

void main() {
  group('avatar setting', () {
    test('an absent or empty value keeps the name-derived colour', () {
      expect(parseProfileAvatar(null), const AutomaticAvatar());
      expect(parseProfileAvatar('  '), const AutomaticAvatar());
      expect(encodeProfileAvatar(const AutomaticAvatar()), isNull);
    });

    test('a #RRGGBB value is a preset colour, anything else a picture', () {
      final colour = parseProfileAvatar('#e6553f');
      expect(colour, isA<ColourAvatar>());
      expect((colour as ColourAvatar).color, profileAvatarPresets.first.color);
      expect(encodeProfileAvatar(colour), '#E6553F');

      expect(
        parseProfileAvatar('photos/me.png'),
        const ImageAvatar('photos/me.png'),
      );
      expect(
        encodeProfileAvatar(const ImageAvatar('photos/me.png')),
        'photos/me.png',
      );
    });

    test('the row cycles automatic, the presets, then automatic again', () {
      ProfileAvatar avatar = const AutomaticAvatar();
      final labels = <String>[];
      for (var i = 0; i < _colours.length + 1; i++) {
        avatar = nextProfileAvatar(avatar);
        labels.add(profileAvatarLabel(avatar, const AppStrings('en')));
      }
      expect(labels, [..._colours, 'Automatic']);
      // A picture has no place in the cycle: the next step goes automatic.
      expect(
        nextProfileAvatar(const ImageAvatar('me.png')),
        const AutomaticAvatar(),
      );
    });

    test(
      'a preset is named in the current language, a picture by its file',
      () {
        const french = AppStrings('fr');
        expect(
          profileAvatarLabel(const AutomaticAvatar(), french),
          'Automatique',
        );
        expect(
          profileAvatarLabel(
            ColourAvatar(profileAvatarPresets.first.color),
            french,
          ),
          'Corail',
        );
        expect(
          profileAvatarLabel(const ImageAvatar('/home/kiosk/moi.png'), french),
          'moi.png',
        );
      },
    );

    test('the profile picture round-trips through the configuration', () {
      for (final avatar in [null, '#E6553F', 'photos/me.png']) {
        final settings = Settings(avatar: avatar);
        expect(Settings.fromMap(settings.toMap()).avatar, avatar);
      }
      expect(const Settings().toMap().containsKey('avatar'), isFalse);
      expect(const Settings().copyWith(avatar: '#E6553F').avatar, '#E6553F');
      expect(
        const Settings(avatar: '#E6553F').copyWith(clearAvatar: true).avatar,
        isNull,
      );
      // An empty string in the file means "automatic", not an empty path.
      expect(Settings.fromMap(const {'avatar': '  '}).avatar, isNull);
    });
  });

  group('battery per controller', () {
    test('a battery follows the event node its driver reports', () async {
      final container = ProviderContainer(
        overrides: [
          connectedGamepadsProvider.overrideWithValue(const [
            InputDeviceInfo(
              eventPath: '/dev/input/event20',
              name: 'Xbox Wireless Controller',
              isGamepad: true,
            ),
            InputDeviceInfo(
              eventPath: '/dev/input/event7',
              name: '8BitDo Pro 2',
              isGamepad: true,
            ),
          ]),
          controllerBatteryPortProvider.overrideWithValue(
            const _FixedBatteries([
              ControllerBattery(
                name: 'Xbox Wireless Controller',
                percent: 80,
                inputNode: 'event20',
              ),
              ControllerBattery(name: '8BitDo Pro 2', percent: 40),
            ]),
          ),
        ],
      );
      addTearDown(container.dispose);
      // The port's first reading lands asynchronously: subscribe, then pump.
      container.read(controllerBatteriesProvider);
      await pumpEventQueue();

      final attached = container.read(controllerBatteriesByDeviceProvider);
      expect(attached['/dev/input/event20']?.percent, 80);
      // No node reported: the controller with the same name takes it.
      expect(attached['/dev/input/event7']?.percent, 40);

      final weakest = container.read(weakestControllerBatteryProvider);
      expect(weakest?.percent, 40);
    });

    test('a wired controller has no entry and no weakest battery', () async {
      final container = ProviderContainer(
        overrides: [
          connectedGamepadsProvider.overrideWithValue(const [
            InputDeviceInfo(
              eventPath: '/dev/input/event3',
              name: 'Generic Gamepad',
              isGamepad: true,
            ),
          ]),
          controllerBatteryPortProvider.overrideWithValue(
            const _FixedBatteries([
              ControllerBattery(name: 'Xbox Wireless Controller', percent: 80),
            ]),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(controllerBatteriesProvider);
      await pumpEventQueue();

      expect(container.read(controllerBatteriesByDeviceProvider), isEmpty);
      expect(container.read(weakestControllerBatteryProvider), isNull);
    });
  });

  group('picture picker', () {
    test('opens in picture mode and lists the pictures first', () async {
      final container = await _container(
        const Settings(),
        library: _FakeLibrary(
          pictures: {
            '/home/kiosk/Photos': ['/home/kiosk/Photos/me.png'],
          },
        ),
      );
      final panel = container.read(gameFoldersPanelProvider.notifier);
      panel.pickPicture();
      await pumpEventQueue();
      expect(
        (container.read(gameFoldersPanelProvider)! as GameFolderBrowser)
            .atRoots,
        isTrue,
      );

      await panel.browse('/home/kiosk');
      final home =
          container.read(gameFoldersPanelProvider)! as GameFolderBrowser;
      expect(home.picksFile, isTrue);
      expect(home.files, isEmpty);
      expect(home.selectedFolder, '/home/kiosk/Photos');

      await panel.browse('/home/kiosk/Photos');
      final photos =
          container.read(gameFoldersPanelProvider)! as GameFolderBrowser;
      expect(photos.files, ['/home/kiosk/Photos/me.png']);
      expect(photos.selectedFile, '/home/kiosk/Photos/me.png');
      // No "Use this folder" row in picture mode.
      expect(photos.selectedFolder, isNull);
      expect(photos.rowCount(const []), 1);
    });

    test('B goes up the folders, then closes the picker', () async {
      final container = await _container(const Settings());
      final panel = container.read(gameFoldersPanelProvider.notifier);
      panel.pickPicture();
      await pumpEventQueue();
      await panel.browse('/home/kiosk');
      panel.back();
      await pumpEventQueue();
      expect(
        (container.read(gameFoldersPanelProvider)! as GameFolderBrowser)
            .atRoots,
        isTrue,
      );
      panel.back();
      expect(container.read(gameFoldersPanelProvider), isNull);
    });

    test('the picked picture is saved and the key round-trips', () async {
      final container = await _container(const Settings());
      await container
          .read(settingsActionsProvider)
          .setAvatarPicture('/home/kiosk/Photos/me.png');
      await _saved(() => container.read(settingsProvider).avatar != null);
      final settings = container.read(settingsProvider);
      expect(settings.avatar, '/home/kiosk/Photos/me.png');
      expect(
        parseProfileAvatar(settings.avatar),
        const ImageAvatar('/home/kiosk/Photos/me.png'),
      );
    });

    test('the row cycles the preset colours and writes the key', () async {
      final container = await _container(const Settings());
      final actions = container.read(settingsActionsProvider);
      await actions.execute(SettingsRowAction.cycleAvatar);
      await _saved(() => container.read(settingsProvider).avatar != null);
      expect(
        parseProfileAvatar(container.read(settingsProvider).avatar),
        ColourAvatar(profileAvatarPresets.first.color),
      );

      // Back to automatic: the key leaves the configuration.
      var settings = container.read(settingsProvider);
      for (var i = 0; i < _colours.length; i++) {
        await actions.execute(SettingsRowAction.cycleAvatar);
        await pumpEventQueue();
      }
      settings = container.read(settingsProvider);
      expect(settings.avatar, isNull);
      expect(settings.toMap().containsKey('avatar'), isFalse);
    });
  });
}
