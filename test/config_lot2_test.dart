import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';
import 'package:toml/toml.dart';

class _ControlledLoader extends ConfigLoader {
  _ControlledLoader(String path) : super(explicitPath: path);

  String? diskText;
  bool failWrite = false;
  Completer<void>? loadGate;
  int saveCount = 0;

  @override
  Future<String?> readText(File file) async {
    if (loadGate != null) await loadGate!.future;
    return diskText;
  }

  @override
  Future<bool> seedIfMissing(String content) async => false;

  @override
  Future<void> writeText(File target, String content) async {
    if (failWrite) throw const FileSystemException('disk full');
    saveCount++;
    diskText = content;
  }
}

class _RealWriteLoader extends ConfigLoader {
  _RealWriteLoader(String path) : super(explicitPath: path);

  Future<void> exposeWriteText(File target, String content) =>
      writeText(target, content);
}

void main() {
  late Directory dir;
  late File file;
  final originalWatch = ConfigLoader.watchDirectory;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('config_lot2');
    file = File('${dir.path}/config.toml');
    ConfigLoader.watchDirectory = (_) => const Stream.empty();
  });

  tearDown(() async {
    ConfigLoader.watchDirectory = originalWatch;
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  group('ConfigLoader.saveGuideBinding', () {
    test(
      'replaces existing guide_binding in [settings] preserving comments and other sections',
      () async {
        const original = '''
# Top comment
[settings]
user_name = "Alice"
# Binding comment
guide_binding = "GAMEPAD_BTN_MODE"
language = "fr"

[[menu]]
name = "Apps"
guide_binding = "DO_NOT_TOUCH"
''';
        await file.writeAsString(original);
        final loader = ConfigLoader(explicitPath: file.path);

        await loader.saveGuideBinding('KEY_F12');

        final updated = await file.readAsString();
        expect(updated, contains('# Top comment'));
        expect(updated, contains('# Binding comment'));
        expect(updated, contains('user_name = "Alice"'));
        expect(updated, contains('language = "fr"'));
        expect(updated, contains('guide_binding = "KEY_F12"'));
        expect(updated, isNot(contains('guide_binding = "GAMEPAD_BTN_MODE"')));
        expect(updated, contains('guide_binding = "DO_NOT_TOUCH"'));
      },
    );

    test('inserts guide_binding under [settings] when absent', () async {
      const original = '''
[settings]
user_name = "Alice"

[[menu]]
name = "Apps"
''';
      await file.writeAsString(original);
      final loader = ConfigLoader(explicitPath: file.path);

      await loader.saveGuideBinding('KEY_HOME');

      final updated = await file.readAsString();
      final lines = updated.split('\n');
      expect(lines[0], '[settings]');
      expect(lines[1], 'guide_binding = "KEY_HOME"');
      expect(lines[2], 'user_name = "Alice"');
      expect(updated, contains('[[menu]]'));
    });

    test('appends [settings] section when absent', () async {
      const original = '''
[[menu]]
name = "Apps"
''';
      await file.writeAsString(original);
      final loader = ConfigLoader(explicitPath: file.path);

      await loader.saveGuideBinding('KEY_ESC');

      final updated = await file.readAsString();
      expect(updated, contains('[[menu]]'));
      expect(updated, contains('\n[settings]\nguide_binding = "KEY_ESC"\n'));
    });

    test('creates config file when missing', () async {
      final loader = ConfigLoader(explicitPath: file.path);

      await loader.saveGuideBinding('GAMEPAD_BTN_START');

      expect(await file.exists(), isTrue);
      expect(
        await file.readAsString(),
        '[settings]\nguide_binding = "GAMEPAD_BTN_START"\n',
      );
    });
  });

  group('ConfigLoader atomic write error handling', () {
    test(
      '_atomicWrite does not update _lastText when writeText throws',
      () async {
        final loader = _ControlledLoader(file.path)
          ..diskText = '[settings]\nuser_name = "Initial"\n';
        final initial = await loader.load();

        final unsaved = initial.withSettings(
          initial.settings.copyWith(
            user: initial.settings.user.copyWith(name: 'Unsaved'),
          ),
        );
        loader.failWrite = true;
        await expectLater(loader.save(unsaved), throwsA(isA<StoreException>()));

        // If the same text later appears on disk, loadIfChanged must treat it as
        // a change because the previous write never succeeded.
        loader.diskText = TomlDocument.fromMap(unsaved.toMap()).toString();
        final reloaded = await loader.loadIfChanged();
        expect(reloaded?.settings.user.name, 'Unsaved');
      },
    );

    test('writeText deletes temporary file when rename fails', () async {
      final dirTarget = Directory('${dir.path}/config.toml');
      await dirTarget.create();
      final loader = _RealWriteLoader(dirTarget.path);

      await expectLater(
        loader.exposeWriteText(File(dirTarget.path), '[settings]\n'),
        throwsA(isA<FileSystemException>()),
      );

      final leftovers = dir
          .listSync()
          .where((e) => e.path.contains('.tmp.'))
          .toList();
      expect(leftovers, isEmpty);
    });
  });

  group('TOML validation, clamping and copyWith', () {
    test('guards NaN and Infinity across float settings', () {
      for (final bad in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        final s = Settings.fromMap({
          'ui_scale': bad,
          'tile_aspect_ratio': bad,
          'corner_radius_fraction': bad,
          'sound_volume': bad,
          'wallpaper_dim': bad,
          'wallpaper_blur': bad,
          'screen_off_minutes': bad,
          'auto_sleep_minutes': bad,
          'panel_saving_level': bad,
          'low_battery_warning_percent': bad,
          'low_controller_battery_warning_percent': bad,
          'battery_eco_threshold_percent': bad,
          'battery_eco_tdp_watts': bad,
          'battery_eco_fps_limit': bad,
          'battery_eco_brightness_percent': bad,
          'ac_tdp_watts': bad,
          'ac_refresh_rate': bad,
          'battery_tdp_watts': bad,
          'battery_refresh_rate': bad,
        });
        expect(s.uiScale, 1.0);
        expect(s.home.tileAspectRatio, 1.0);
        expect(s.home.cornerRadiusFraction, 0.012);
        expect(s.sound.volume, 0.7);
        expect(s.home.wallpaperDim, 0.0);
        expect(s.home.wallpaperBlur, 0.0);
        expect(
          s.energy.screenOffMinutes,
          EnergySettings.defaultScreenOffMinutes,
        );
        expect(
          s.energy.autoSleepMinutes,
          EnergySettings.defaultAutoSleepMinutes,
        );
        expect(s.energy.panelSavingLevel, 0);
        expect(
          s.eco.thresholdPercent,
          BatteryEcoSettings.defaultThresholdPercent,
        );
        expect(s.eco.tdpWatts, BatteryEcoSettings.defaultTdpWatts);
        expect(s.eco.fpsLimit, BatteryEcoSettings.defaultFpsLimit);
        expect(
          s.eco.brightnessPercent,
          BatteryEcoSettings.defaultBrightnessPercent,
        );
        expect(
          s.powerProfile.acTdpWatts,
          PowerProfileSettings.defaultAcTdpWatts,
        );
        expect(
          s.powerProfile.acRefreshRate,
          PowerProfileSettings.defaultAcRefreshRate,
        );
        expect(
          s.powerProfile.batteryTdpWatts,
          PowerProfileSettings.defaultBatteryTdpWatts,
        );
        expect(
          s.powerProfile.batteryRefreshRate,
          PowerProfileSettings.defaultBatteryRefreshRate,
        );
      }
    });

    test('clamps tile_aspect_ratio and corner_radius_fraction from TOML', () {
      final low = LauncherConfig.fromMap(
        TomlDocument.parse('''
[settings]
tile_aspect_ratio = -1.0
corner_radius_fraction = -0.2
sound_volume = -0.5
ui_scale = 0.1
''').toMap(),
      ).settings;
      expect(low.home.tileAspectRatio, HomeSettings.minTileAspectRatio);
      expect(
        low.home.cornerRadiusFraction,
        HomeSettings.minCornerRadiusFraction,
      );
      expect(low.sound.volume, 0.0);
      expect(low.uiScale, Settings.minUiScale);

      final zero = LauncherConfig.fromMap(
        TomlDocument.parse('''
[settings]
tile_aspect_ratio = 0.0
corner_radius_fraction = 0.0
''').toMap(),
      ).settings;
      expect(zero.home.tileAspectRatio, HomeSettings.minTileAspectRatio);
      expect(zero.home.cornerRadiusFraction, 0.0);

      final high = LauncherConfig.fromMap(
        TomlDocument.parse('''
[settings]
tile_aspect_ratio = 99.0
corner_radius_fraction = 2.0
sound_volume = 5.0
ui_scale = 9.0
''').toMap(),
      ).settings;
      expect(high.home.tileAspectRatio, HomeSettings.maxTileAspectRatio);
      expect(
        high.home.cornerRadiusFraction,
        HomeSettings.maxCornerRadiusFraction,
      );
      expect(high.sound.volume, 1.0);
      expect(high.uiScale, Settings.maxUiScale);
    });

    test('negative or zero session timeouts fall back to defaults', () {
      final s = LauncherConfig.fromMap(
        TomlDocument.parse('''
[settings]
launch_timeout_ms = -100
close_timeout_ms = 0
''').toMap(),
      ).settings;
      expect(s.session.launchTimeout, const Duration(seconds: 8));
      expect(s.session.closeTimeout, const Duration(seconds: 5));
    });

    test('non-finite TOML literals are handled safely', () {
      final s = LauncherConfig.fromMap(
        TomlDocument.parse('''
[settings]
ui_scale = nan
tile_aspect_ratio = inf
corner_radius_fraction = -inf
sound_volume = nan
wallpaper_dim = nan
wallpaper_blur = inf
''').toMap(),
      ).settings;
      expect(s.uiScale, 1.0);
      expect(s.home.tileAspectRatio, 1.0);
      expect(s.home.cornerRadiusFraction, 0.012);
      expect(s.sound.volume, 0.7);
      expect(s.home.wallpaperDim, 0.0);
      expect(s.home.wallpaperBlur, 0.0);
    });

    test(
      'wrong types on wallpaper_dim, wallpaper_blur and track_play_time fall back safely',
      () {
        final s = Settings.fromMap(const {
          'wallpaper_dim': 'bright',
          'wallpaper_blur': true,
          'track_play_time': 'nope',
        });
        expect(s.home.wallpaperDim, 0.0);
        expect(s.home.wallpaperBlur, 0.0);
        expect(s.trackPlayTime, isTrue);
      },
    );

    test('HomeSettings.copyWith(clearBackground: true) clears background', () {
      const home = HomeSettings(background: 'bg.png');
      expect(home.copyWith(clearBackground: true).background, isNull);
      expect(
        home
            .copyWith(background: 'other.png', clearBackground: true)
            .background,
        isNull,
      );
      expect(home.copyWith().background, 'bg.png');
    });
  });

  group('ConfigNotifier', () {
    test(
      'saveSettings called while build() is loading waits and persists',
      () async {
        final gate = Completer<void>();
        final loader = _ControlledLoader(file.path)
          ..diskText = '''
[settings]
user_name = "Alice"
language = "fr"

[[menu]]
name = "Apps"
'''
          ..loadGate = gate;
        final container = ProviderContainer(
          overrides: [configLoaderProvider.overrideWithValue(loader)],
        );
        addTearDown(container.dispose);

        // Start loading but keep it gated.
        final initialLoad = container.read(configProvider.future);
        expect(container.read(configProvider).value, isNull);

        // Call saveSettings while still loading.
        final saveFuture = container
            .read(configProvider.notifier)
            .saveSettings(const Settings(animations: false));

        // Release initial load.
        gate.complete();
        await Future.wait([initialLoad, saveFuture]);

        expect(loader.saveCount, 1);
        final saved = container.read(configProvider).requireValue;
        expect(saved.settings.animations, isFalse);
        expect(saved.settings.user.name, 'Alice');
        expect(saved.settings.language, 'fr');
        expect(saved.sections.single.name, 'Apps');
        expect(loader.diskText, contains('animations = false'));
      },
    );

    test('recovers queue after a failing mutation', () async {
      final loader = _ControlledLoader(file.path)
        ..diskText = '[settings]\nuser_name = "Start"\n';
      final container = ProviderContainer(
        overrides: [configLoaderProvider.overrideWithValue(loader)],
      );
      addTearDown(container.dispose);

      final config = await container.read(configProvider.future);
      final notifier = container.read(configProvider.notifier);

      loader.failWrite = true;
      await expectLater(
        notifier.saveSettings(
          config.settings.copyWith(
            user: config.settings.user.copyWith(name: 'Fail'),
          ),
        ),
        throwsA(isA<StoreException>()),
      );
      expect(
        container.read(configProvider).requireValue.settings.user.name,
        'Start',
      );

      loader.failWrite = false;
      await notifier.saveSettings(
        config.settings.copyWith(
          user: config.settings.user.copyWith(name: 'Recovered'),
        ),
      );
      expect(
        container.read(configProvider).requireValue.settings.user.name,
        'Recovered',
      );
      expect(loader.diskText, contains('Recovered'));
    });
  });
}
