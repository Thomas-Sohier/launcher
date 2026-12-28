import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_audio/launcher_audio.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/audio/application/audio_route_volume_store.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_levels_store.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';

class _FakeRoutePort implements AudioRoutePort {
  _FakeRoutePort(this.routes);

  List<AudioRoute> routes;

  @override
  Future<List<AudioRoute>> listRoutes() async => routes;

  @override
  Future<void> setDefault(String id) async {
    routes = [
      for (final route in routes) route.copyWith(isDefault: route.id == id),
    ];
  }
}

class _FakeQuickPort implements QuickSettingsPort {
  final volumes = <double>[];
  bool failVolume = false;

  @override
  Future<void> setVolume(double value) async {
    if (failVolume) {
      throw const QuickSettingsException(QuickSetting.volume, 'pipewire busy');
    }
    volumes.add(value);
  }

  @override
  Future<double?> readBrightness() async => null;
  @override
  Future<QuickSettings> read() async => const QuickSettings();
  @override
  Future<TdpRange?> readTdp() async => null;
  @override
  Future<void> setBrightness(double value) async {}
  @override
  Future<void> setVolumeMuted({required bool muted}) async {}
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
    'FileAudioRouteVolumeStore round-trips, clamps, filters unknown kinds, and tolerates corruption',
    () async {
      final dir = await Directory.systemTemp.createTemp('audio_route_vol_');
      addTearDown(() => dir.delete(recursive: true));
      final file = p.join(dir.path, 'audio_route_volumes.json');
      final store = FileAudioRouteVolumeStore(path: file);

      expect(await store.read(), isEmpty);

      await store.write({'speakers': 0.7, 'headphones': 0.25});
      expect(await store.read(), {'speakers': 0.7, 'headphones': 0.25});

      await File(file).writeAsString(
        '{"version": 1, "volumes": {"bluetooth": 1.5, "usb": -0.3, "bogus": 0.5, "display": "nope"}}',
      );
      expect(await store.read(), {'bluetooth': 1.0, 'usb': 0.0});

      await File(file).writeAsString('{broken');
      expect(await store.read(), isEmpty);
    },
  );

  test(
    'QuickLevelsKeeper saves volume under the active AudioRouteKind',
    () async {
      final routePort = _FakeRoutePort(const [
        AudioRoute(
          id: '1',
          name: 'Speakers',
          isDefault: true,
          kind: AudioRouteKind.speakers,
        ),
        AudioRoute(
          id: '2',
          name: 'WH-1000XM5',
          isDefault: false,
          kind: AudioRouteKind.bluetooth,
        ),
      ]);
      final routeVolumeStore = MemoryAudioRouteVolumeStore();
      final container = ProviderContainer(
        overrides: [
          audioRoutePortProvider.overrideWithValue(routePort),
          audioRouteVolumeStoreProvider.overrideWithValue(routeVolumeStore),
          quickSettingsPortProvider.overrideWithValue(_FakeQuickPort()),
          quickLevelsStoreProvider.overrideWithValue(MemoryQuickLevelsStore()),
          quickDelayProvider.overrideWithValue((_) async {}),
        ],
      );
      addTearDown(container.dispose);

      // Before routes are loaded, active route kind is unknown.
      final keeper = container.read(quickLevelsKeeperProvider);
      await keeper.rememberVolume(0.4);
      expect(await routeVolumeStore.read(), isEmpty);

      await container.read(audioRoutesProvider.notifier).refresh();
      await keeper.rememberVolume(0.65);
      expect(await routeVolumeStore.read(), {'speakers': 0.65});

      await container.read(audioRoutesProvider.notifier).setRoute('2');
      await keeper.rememberVolume(0.3);
      expect(await routeVolumeStore.read(), {
        'speakers': 0.65,
        'bluetooth': 0.3,
      });
    },
  );

  test(
    'switching audio route restores saved volume for the new route kind',
    () async {
      final routePort = _FakeRoutePort(const [
        AudioRoute(
          id: '1',
          name: 'Speakers',
          isDefault: true,
          kind: AudioRouteKind.speakers,
        ),
        AudioRoute(
          id: '2',
          name: 'Headset',
          isDefault: false,
          kind: AudioRouteKind.headphones,
        ),
        AudioRoute(
          id: '3',
          name: 'TV',
          isDefault: false,
          kind: AudioRouteKind.display,
        ),
      ]);
      final quickPort = _FakeQuickPort();
      final routeVolumeStore = MemoryAudioRouteVolumeStore({
        'speakers': 0.8,
        'headphones': 0.25,
      });
      final container = ProviderContainer(
        overrides: [
          audioRoutePortProvider.overrideWithValue(routePort),
          audioRouteVolumeStoreProvider.overrideWithValue(routeVolumeStore),
          quickSettingsPortProvider.overrideWithValue(quickPort),
          quickLevelsStoreProvider.overrideWithValue(MemoryQuickLevelsStore()),
          quickDelayProvider.overrideWithValue((_) async {}),
        ],
      );
      addTearDown(container.dispose);

      final routes = container.read(audioRoutesProvider.notifier);
      // Initial discovery does not overwrite current volume.
      await routes.refresh();
      expect(quickPort.volumes, isEmpty);

      // Switching to headphones restores saved headphones volume.
      expect(await routes.setRoute('2'), isTrue);
      expect(quickPort.volumes, [0.25]);

      // Switching to display with no saved volume does nothing.
      expect(await routes.setRoute('3'), isTrue);
      expect(quickPort.volumes, [0.25]);

      // External route change detected on refresh restores saved speakers volume.
      routePort.routes = [
        for (final route in routePort.routes)
          route.copyWith(isDefault: route.id == '1'),
      ];
      await routes.refresh();
      expect(quickPort.volumes, [0.25, 0.8]);

      // Refreshing with the same default kind does not reapply volume.
      await routes.refresh();
      expect(quickPort.volumes, [0.25, 0.8]);
    },
  );

  test(
    'a failing setVolume does not break switching the audio output route',
    () async {
      final routePort = _FakeRoutePort(const [
        AudioRoute(
          id: '1',
          name: 'Speakers',
          isDefault: true,
          kind: AudioRouteKind.speakers,
        ),
        AudioRoute(
          id: '2',
          name: 'Headset',
          isDefault: false,
          kind: AudioRouteKind.headphones,
        ),
      ]);
      final quickPort = _FakeQuickPort()..failVolume = true;
      final container = ProviderContainer(
        overrides: [
          audioRoutePortProvider.overrideWithValue(routePort),
          audioRouteVolumeStoreProvider.overrideWithValue(
            MemoryAudioRouteVolumeStore({'headphones': 0.3}),
          ),
          quickSettingsPortProvider.overrideWithValue(quickPort),
        ],
      );
      addTearDown(container.dispose);

      final routes = container.read(audioRoutesProvider.notifier);
      await routes.refresh();
      expect(await routes.setRoute('2'), isTrue);
      expect(
        container.read(audioRoutesProvider).firstWhere((r) => r.isDefault).id,
        '2',
      );
    },
  );
}
