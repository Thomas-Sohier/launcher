import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_moonlight/launcher_moonlight.dart';
import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/catalog/catalog_provider.dart';
import 'package:switch_launcher/src/features/settings/application/moonlight_settings_provider.dart';

class _Settings extends MoonlightSettingsNotifier {
  _Settings(this.config);
  final MoonlightConfig config;

  @override
  Future<MoonlightConfig> build() async => config;
}

class _Helper extends MoonlightHelperClient {
  _Helper({this.apps = const [], this.artworkBytes, this.appsError});

  final List<MoonlightApplication> apps;
  final List<int>? artworkBytes;
  final Object? appsError;
  final List<String> calls = [];

  @override
  Future<List<MoonlightApplication>> applications(String host) async {
    calls.add('apps:$host');
    if (appsError != null) throw appsError!;
    return apps;
  }

  @override
  Future<Uri?> artwork(String host, int appId, String output) async {
    calls.add('artwork:$host:$appId');
    if (artworkBytes == null) {
      throw const MoonlightHelperException('artwork unavailable');
    }
    final file = File(output);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(artworkBytes!);
    return file.uri;
  }
}

MoonlightConfig _config({bool selected = true, String hostId = 'mock-host'}) =>
    MoonlightConfig(
      hosts: [MoonlightHost(id: hostId, name: 'Mock PC', address: '10.0.0.27')],
      selectedHostId: selected ? hostId : null,
    );

ProviderContainer _container(
  MoonlightConfig config,
  _Helper helper, {
  String? cacheRoot,
}) => ProviderContainer(
  retry: (retryCount, error) => null,
  overrides: [
    moonlightSettingsProvider.overrideWith(() => _Settings(config)),
    moonlightHelperProvider.overrideWithValue(helper),
    if (cacheRoot != null)
      moonlightArtworkCacheRootProvider.overrideWithValue(cacheRoot),
  ],
);

void main() {
  test('step 1: no selected host produces an empty catalogue', () async {
    final helper = _Helper();
    final container = _container(_config(selected: false), helper);
    addTearDown(container.dispose);

    expect(await container.read(moonlightCatalogProvider.future), isEmpty);
    expect(helper.calls, isEmpty);
  });

  test(
    'step 2: application metadata becomes a launchable catalogue entry',
    () async {
      final image = await File(
        '${Directory.systemTemp.path}/moonlight-direct.png',
      ).writeAsBytes(_png);
      addTearDown(() => image.delete());
      final helper = _Helper(
        apps: [
          MoonlightApplication(id: 42, title: 'Desktop', artwork: image.uri),
        ],
      );
      final container = _container(_config(), helper);
      addTearDown(container.dispose);

      final entry = (await container.read(
        moonlightCatalogProvider.future,
      )).single;
      expect(entry.id, 'moonlight:mock-host:42');
      expect(entry.title, 'Desktop');
      expect(entry.source.kind, CatalogSourceKind.moonlight);
      expect(entry.launchSpec.profile, AppProfile.realtime);
      expect(entry.launchSpec.guideAction, GuideAction.openMenu);
      expect(entry.artwork, image.uri);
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
      expect(helper.calls, ['apps:10.0.0.27']);
    },
  );

  test(
    'step 3: missing metadata artwork is downloaded and validated',
    () async {
      const hostId = 'mock-host';
      final cache = await Directory.systemTemp.createTemp('moonlight-cache-');
      addTearDown(() => cache.delete(recursive: true));
      final helper = _Helper(
        apps: const [MoonlightApplication(id: 7, title: 'Remote Game')],
        artworkBytes: _png,
      );
      final container = _container(
        _config(hostId: hostId),
        helper,
        cacheRoot: cache.path,
      );
      addTearDown(container.dispose);

      final entry = (await container.read(
        moonlightCatalogProvider.future,
      )).single;
      expect(entry.artwork, isNotNull);
      expect(await File(entry.artwork!.toFilePath()).readAsBytes(), _png);
      expect(helper.calls, ['apps:10.0.0.27', 'artwork:10.0.0.27:7']);
    },
  );

  test(
    'step 4: unavailable artwork does not discard the application',
    () async {
      const hostId = 'mock-host-unavailable';
      final cache = await Directory.systemTemp.createTemp('moonlight-cache-');
      addTearDown(() => cache.delete(recursive: true));
      final helper = _Helper(
        apps: const [MoonlightApplication(id: 8, title: 'No Cover')],
      );
      final container = _container(
        _config(hostId: hostId),
        helper,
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
    final helper = _Helper(
      appsError: const MoonlightHelperException('Sunshine offline'),
    );
    final container = _container(_config(), helper);
    addTearDown(container.dispose);

    await expectLater(
      container.read(moonlightCatalogProvider.future),
      throwsA(isA<MoonlightHelperException>()),
    );
  });
}

const _png = <int>[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
