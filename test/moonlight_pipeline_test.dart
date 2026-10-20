import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_moonlight/launcher_moonlight.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/settings/application/moonlight_settings_provider.dart';
import 'package:switch_launcher/src/providers/moonlight_providers.dart';

class _Settings extends MoonlightSettingsNotifier {
  _Settings(this.config);
  final MoonlightConfig config;

  @override
  Future<MoonlightConfig> build() async => config;
}

class _Backend implements MoonlightPort {
  _Backend({this.apps = const [], this.artworkBytes, this.appsError});

  final List<MoonlightApplication> apps;
  final List<int>? artworkBytes;
  final Object? appsError;
  final List<String> calls = [];

  @override
  Future<String> version() async => 'test';

  @override
  Future<String?> discoverHost() async => null;

  @override
  Future<void> pair(String host, {String? pin}) async {}

  @override
  MoonlightLaunch streamLaunch({
    required String host,
    required String application,
    required MoonlightProfile profile,
  }) {
    final command = MoonlightCommand.stream(
      host: host,
      application: application,
      profile: profile,
    );
    return MoonlightLaunch(
      executable: 'moonlight',
      arguments: command.processArguments,
    );
  }

  @override
  Future<List<MoonlightApplication>> applications(String host) async {
    calls.add('apps:$host');
    if (appsError != null) throw appsError!;
    return apps;
  }

  @override
  Future<MoonlightArtwork?> artwork(String host, int appId) async {
    calls.add('artwork:$host:$appId');
    if (artworkBytes == null) {
      throw const MoonlightException('artwork unavailable');
    }
    return MoonlightArtwork(Uint8List.fromList(artworkBytes!));
  }
}

MoonlightConfig _config({bool selected = true, String hostId = 'mock-host'}) =>
    MoonlightConfig(
      hosts: [MoonlightHost(id: hostId, name: 'Mock PC', address: '10.0.0.27')],
      selectedHostId: selected ? hostId : null,
    );

ProviderContainer _container(
  MoonlightConfig config,
  _Backend backend, {
  String? cacheRoot,
}) => ProviderContainer(
  retry: (retryCount, error) => null,
  overrides: [
    moonlightSettingsProvider.overrideWith(() => _Settings(config)),
    moonlightPortProvider.overrideWithValue(backend),
    if (cacheRoot != null)
      moonlightArtworkCacheRootProvider.overrideWithValue(cacheRoot),
  ],
);

void main() {
  test('step 1: no selected host produces an empty catalogue', () async {
    final backend = _Backend();
    final container = _container(_config(selected: false), backend);
    addTearDown(container.dispose);

    expect(await container.read(moonlightCatalogProvider.future), isEmpty);
    expect(backend.calls, isEmpty);
  });

  test(
    'step 2: application metadata becomes a launchable catalogue entry',
    () async {
      final cache = await Directory.systemTemp.createTemp('moonlight-cache-');
      addTearDown(() => cache.delete(recursive: true));
      // No artwork on the host: the entry keeps its metadata, without an image.
      final backend = _Backend(
        apps: const [MoonlightApplication(id: 42, title: 'Desktop')],
      );
      final container = _container(_config(), backend, cacheRoot: cache.path);
      addTearDown(container.dispose);

      final entry = (await container.read(
        moonlightCatalogProvider.future,
      )).single;
      expect(entry.id, 'moonlight:mock-host:42');
      expect(entry.title, 'Desktop');
      expect(entry.source.kind, CatalogSourceKind.moonlight);
      expect(entry.launchSpec.profile, AppProfile.realtime);
      expect(entry.launchSpec.guideAction, GuideAction.openMenu);
      expect(entry.artwork, isNull);
      expect(
        entry.launchSpec.arguments,
        containsAllInOrder([
          'stream',
          '-width',
          '1920',
          '-height',
          '1080',
          '-fps',
          '60',
          '-app',
          'Desktop',
          '10.0.0.27',
        ]),
      );
      expect(backend.calls, ['apps:10.0.0.27', 'artwork:10.0.0.27:42']);
    },
  );

  test(
    'step 3: missing metadata artwork is downloaded and validated',
    () async {
      const hostId = 'mock-host';
      final cache = await Directory.systemTemp.createTemp('moonlight-cache-');
      addTearDown(() => cache.delete(recursive: true));
      final backend = _Backend(
        apps: const [MoonlightApplication(id: 7, title: 'Remote Game')],
        artworkBytes: _png,
      );
      final container = _container(
        _config(hostId: hostId),
        backend,
        cacheRoot: cache.path,
      );
      addTearDown(container.dispose);

      final entry = (await container.read(
        moonlightCatalogProvider.future,
      )).single;
      expect(entry.artwork, isNotNull);
      expect(await File(entry.artwork!.toFilePath()).readAsBytes(), _png);
      expect(backend.calls, ['apps:10.0.0.27', 'artwork:10.0.0.27:7']);
    },
  );

  test(
    'step 4: unavailable artwork does not discard the application',
    () async {
      const hostId = 'mock-host-unavailable';
      final cache = await Directory.systemTemp.createTemp('moonlight-cache-');
      addTearDown(() => cache.delete(recursive: true));
      final backend = _Backend(
        apps: const [MoonlightApplication(id: 8, title: 'No Cover')],
      );
      final container = _container(
        _config(hostId: hostId),
        backend,
        cacheRoot: cache.path,
      );
      addTearDown(container.dispose);

      final entry = (await container.read(
        moonlightCatalogProvider.future,
      )).single;
      expect(entry.title, 'No Cover');
      expect(entry.artwork, isNull);
    },
  );

  test('step 5: application-list failure is exposed by the provider', () async {
    final backend = _Backend(
      appsError: const MoonlightException('Sunshine offline'),
    );
    final container = _container(_config(), backend);
    addTearDown(container.dispose);

    await expectLater(
      container.read(moonlightCatalogProvider.future),
      throwsA(isA<MoonlightException>()),
    );
  });
}

const _png = <int>[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
