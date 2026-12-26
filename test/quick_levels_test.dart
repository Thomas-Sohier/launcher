import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/quick_menu/application/quick_levels_store.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';

class _FakeQuickPort implements QuickSettingsPort {
  double brightness = 0.5;
  double volume = 0.4;
  int failVolumeAttempts = 0;
  int failBrightnessAttempts = 0;
  final calls = <String>[];

  @override
  Future<double?> readBrightness() async => brightness;

  @override
  Future<QuickSettings> read() async =>
      QuickSettings(brightness: brightness, volume: volume);

  @override
  Future<TdpRange?> readTdp() async => null;

  @override
  Future<void> setBrightness(double value) async {
    if (failBrightnessAttempts > 0) {
      failBrightnessAttempts--;
      throw const QuickSettingsException(
        QuickSetting.brightness,
        'logind starting',
      );
    }
    brightness = value;
    calls.add('b:${value.toStringAsFixed(2)}');
  }

  @override
  Future<void> setVolume(double value) async {
    if (failVolumeAttempts > 0) {
      failVolumeAttempts--;
      throw const QuickSettingsException(
        QuickSetting.volume,
        'pipewire starting',
      );
    }
    volume = value;
    calls.add('v:${value.toStringAsFixed(2)}');
  }

  @override
  Future<void> setVolumeMuted({required bool muted}) async {
    calls.add('mute:$muted');
  }

  @override
  Future<void> setPerformanceProfile(String id) async {}
  @override
  Future<void> setTdp(int watts) async {}
  @override
  Future<void> setGpuClock(int? mhz) async {}
  @override
  Future<void> setCpuBoost({required bool enabled}) async {}
  @override
  Future<void> setSmt({required bool enabled}) async {}
  @override
  Future<void> setCpuCores(int count) async {}
  @override
  Future<void> dispose() async {}
}

void main() {
  test(
    'FileQuickLevelsStore round-trips, clamps, and tolerates corruption',
    () async {
      final dir = await Directory.systemTemp.createTemp('quick_levels_test_');
      addTearDown(() => dir.delete(recursive: true));
      final file = p.join(dir.path, 'quick_levels.json');
      final store = FileQuickLevelsStore(path: file);

      expect(await store.read(), QuickLevels.empty);

      await store.write(const QuickLevels(brightness: 0.65, volume: 0.35));
      expect(
        await store.read(),
        const QuickLevels(brightness: 0.65, volume: 0.35),
      );

      await File(file).writeAsString('{"brightness": 1.8, "volume": -0.2}');
      expect(
        await store.read(),
        const QuickLevels(brightness: 1.0, volume: 0.0),
      );

      await File(file).writeAsString('{broken');
      expect(await store.read(), QuickLevels.empty);
    },
  );

  test(
    'QuickLevelsKeeper restores brightness and volume across cold-boot retries',
    () async {
      final port = _FakeQuickPort()
        ..failBrightnessAttempts = 1
        ..failVolumeAttempts = 2;
      final store = MemoryQuickLevelsStore(
        const QuickLevels(brightness: 0.75, volume: 0.3),
      );

      final keeper = QuickLevelsKeeper(
        port: port,
        store: store,
        delay: (_) async {},
      );
      addTearDown(keeper.dispose);
      await pumpEventQueue();

      expect(port.brightness, 0.75);
      expect(port.volume, 0.3);
      expect(port.calls, containsAll(['b:0.75', 'v:0.30']));
    },
  );

  test(
    'QuickSettingsNotifier persists brightness and volume adjustments to store',
    () async {
      final port = _FakeQuickPort();
      final store = MemoryQuickLevelsStore();
      final container = ProviderContainer(
        overrides: [
          quickSettingsPortProvider.overrideWithValue(port),
          quickLevelsStoreProvider.overrideWithValue(store),
          quickDelayProvider.overrideWithValue((_) async {}),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(quickSettingsProvider.notifier);
      await notifier.load();
      await notifier.adjust(QuickRow.brightness, 1);
      await notifier.stepVolume(-1);

      expect(store.levels.brightness, 0.55);
      expect(store.levels.volume, 0.35);
    },
  );
}
