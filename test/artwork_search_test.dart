import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/artwork_search/application/online_artwork_search.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_candidate.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_search_state.dart';
import 'package:switch_launcher/src/features/artwork_search/models/game_metadata.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/catalog/presentation/application_meta.dart';
import 'package:switch_launcher/src/i18n/strings.dart';

/// Minimal valid 1x1 PNG header + bytes accepted by `isValidArtworkBytes`.
final _validPng = Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
]);

void main() {
  group('OnlineArtworkSearch', () {
    late HttpServer server;
    late Uri baseUri;
    String? receivedAuthHeader;

    setUp(() async {
      receivedAuthHeader = null;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      baseUri = Uri.parse('http://127.0.0.1:${server.port}');
      server.listen((request) async {
        final path = request.uri.path;
        if (path == '/api/storesearch/') {
          request.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'items': [
                  {'id': 480490, 'name': 'Prey'},
                  {'id': 1145360, 'name': 'Hades'},
                ],
              }),
            );
        } else if (path.startsWith('/api/v2/search/autocomplete/')) {
          receivedAuthHeader = request.headers.value(
            HttpHeaders.authorizationHeader,
          );
          request.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'success': true,
                'data': [
                  {'id': 999, 'name': 'Prey (2017)'},
                ],
              }),
            );
        } else if (path == '/api/v2/grids/game/999') {
          request.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'success': true,
                'data': [
                  {
                    'id': 42,
                    'url': '$baseUri/sgdb/42.png',
                    'thumb': '$baseUri/sgdb/42_thumb.png',
                    'width': 600,
                    'height': 900,
                  },
                ],
              }),
            );
        } else if (path == '/api/appdetails') {
          request.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                '480490': {
                  'success': true,
                  'data': {
                    'name': 'Prey',
                    'short_description':
                        'Wake up aboard <b>Talos I</b> in 2032.',
                    'genres': [
                      {'description': 'Action'},
                      {'description': 'Adventure'},
                    ],
                    'developers': ['Arkane Studios'],
                    'publishers': ['Bethesda Softworks'],
                    'release_date': {'date': '5 May, 2017'},
                    'metacritic': {'score': 82},
                    'controller_support': 'full',
                  },
                },
              }),
            );
        } else if (path == '/sgdb/42.png') {
          request.response
            ..statusCode = HttpStatus.ok
            ..add(_validPng);
        } else if (path == '/bad.txt') {
          request.response
            ..statusCode = HttpStatus.ok
            ..write('not an image');
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });
    });

    tearDown(() => server.close(force: true));

    test('searches Steam Store without an API key', () async {
      final search = OnlineArtworkSearch(
        steamStoreBase: baseUri,
        steamGridDbBase: baseUri,
        steamCdnBase: baseUri,
      );
      final results = await search.search('Prey');
      expect(receivedAuthHeader, isNull);
      expect(results, hasLength(2));
      expect(results.first.provider, ArtworkProviderKind.steamStore);
      expect(results.first.title, 'Prey');
      expect(
        results.first.imageUrl.path,
        '/steam/apps/480490/library_600x900_2x.jpg',
      );
      expect(
        results.first.fallbackImageUrl?.path,
        '/steam/apps/480490/header.jpg',
      );
    });

    test('combines SteamGridDB and Steam Store when API key is set', () async {
      final search = OnlineArtworkSearch(
        steamStoreBase: baseUri,
        steamGridDbBase: baseUri,
        steamCdnBase: baseUri,
      );
      final results = await search.search(
        'Prey',
        steamGridDbApiKey: 'secret-key-123',
      );
      expect(receivedAuthHeader, 'Bearer secret-key-123');
      expect(results, hasLength(3));
      expect(results.first.provider, ArtworkProviderKind.steamGridDb);
      expect(results.first.title, 'Prey (2017)');
      expect(results[1].provider, ArtworkProviderKind.steamStore);
    });

    test('download returns valid image bytes and rejects non-images', () async {
      final search = OnlineArtworkSearch(
        steamStoreBase: baseUri,
        steamGridDbBase: baseUri,
        steamCdnBase: baseUri,
      );
      final ok = await search.download(baseUri.replace(path: '/sgdb/42.png'));
      expect(ok, _validPng);

      final invalid = await search.download(baseUri.replace(path: '/bad.txt'));
      expect(invalid, isNull);

      final missing = await search.download(baseUri.replace(path: '/404.png'));
      expect(missing, isNull);
    });

    test('parses direct Steam and SteamGridDB ID queries', () {
      expect(parseArtworkQuery('480490'), isA<SteamIdQuery>());
      expect((parseArtworkQuery('steam:480490') as SteamIdQuery).appId, 480490);
      expect((parseArtworkQuery('sgdb:999') as SteamGridDbIdQuery).gameId, 999);
      expect(
        (parseArtworkQuery('Hades II') as TextArtworkQuery).term,
        'Hades II',
      );
    });

    test(
      'supports direct Steam ID and SGDB ID search and fetches metadata',
      () async {
        final search = OnlineArtworkSearch(
          steamStoreBase: baseUri,
          steamGridDbBase: baseUri,
          steamCdnBase: baseUri,
        );

        final bySteamId = await search.search('480490');
        expect(bySteamId, hasLength(1));
        expect(bySteamId.single.steamAppId, 480490);
        expect(bySteamId.single.title, 'Prey');

        final bySgdbId = await search.search(
          'sgdb:999',
          steamGridDbApiKey: 'secret-key-123',
        );
        expect(bySgdbId, hasLength(1));
        expect(bySgdbId.single.steamGridDbId, 999);

        final meta = await search.fetchMetadata(steamAppId: 480490);
        expect(meta, isNotNull);
        expect(meta!.title, 'Prey');
        expect(meta.summary, 'Wake up aboard Talos I in 2032.');
        expect(meta.genres, ['Action', 'Adventure']);
        expect(meta.developers, ['Arkane Studios']);
        expect(meta.releaseYear, 2017);
        expect(meta.metacriticScore, 82);
        expect(meta.controllerSupport, 'full');

        final roundTripped = GameMetadata.fromJson(meta.toJson());
        expect(roundTripped, meta);
      },
    );
  });

  group('Home applicationSource metadata formatting', () {
    const strings = AppStrings('fr');
    const manualApp = CatalogApplicationAdapter(
      namespace: 'local',
      sourceId: 'prey',
      source: CatalogSource(kind: CatalogSourceKind.manual),
      title: 'Prey',
      launchSpec: ApplicationLaunchSpec(executable: 'prey'),
    );

    test(
      'omits noisy Local label for manual apps without badge or metadata',
      () {
        expect(applicationSource(manualApp, strings), isEmpty);
      },
    );

    test('formats genre, release year and Metacritic when metadata exists', () {
      const meta = GameMetadata(
        title: 'Prey',
        genres: ['Action', 'RPG'],
        developers: ['Arkane Studios'],
        releaseYear: 2017,
        metacriticScore: 82,
      );
      expect(
        applicationSource(manualApp, strings, metadata: meta),
        'Action · 2017 · ★ 82',
      );
    });
  });

  group('ArtworkSearchState grid navigation', () {
    List<ArtworkCandidate> makeCandidates(int count) => [
      for (var i = 0; i < count; i++)
        ArtworkCandidate(
          id: '$i',
          title: 'Game $i',
          thumbnailUrl: Uri.parse('https://example.test/$i.jpg'),
          imageUrl: Uri.parse('https://example.test/$i.jpg'),
          provider: ArtworkProviderKind.steamStore,
        ),
    ];

    test('moves across rows and clamps to last item on partial row', () {
      var state = ArtworkSearchState(
        target: const ArtworkSearchTarget(catalogId: 'steam:1', title: 'Prey'),
        query: 'Prey',
        status: ArtworkSearchStatus.ready,
        results: makeCandidates(6),
      );
      state = state.moveGrid(dCol: 1);
      expect(state.selectedIndex, 1);
      state = state.moveGrid(dRow: 1);
      expect(state.selectedIndex, 3);
      state = state.moveGrid(dRow: -1);
      expect(state.selectedIndex, 1);
      // From col 1 of row 1 (index 3) down to partial row (index 4 only) clamps to 4.
      state = state
          .copyWith(results: makeCandidates(5), selectedIndex: 3)
          .moveGrid(dRow: 1);
      expect(state.selectedIndex, 4);
    });
  });

  group('SourcesSettings artwork persistence', () {
    test('round-trips steamGridDbApiKey and customArtworks via Settings', () {
      const original = Settings(
        sources: SourcesSettings(
          steamGridDbApiKey: 'abc123',
          customArtworks: {
            'steam:480490': '/home/thomas/.config/switch-launcher/covers/a.img',
          },
        ),
      );
      final restored = Settings.fromMap(original.toMap());
      expect(restored.sources.steamGridDbApiKey, 'abc123');
      expect(restored.sources.customArtworks, {
        'steam:480490': '/home/thomas/.config/switch-launcher/covers/a.img',
      });
      expect(restored, original);
    });
  });

  group('ConsoleFocusBorder layout stability', () {
    test('lerping between idle Border and ConsoleFocusBorder keeps constant '
        'dimensions so card and popup heights never bounce', () {
      final style = LauncherTheme(accent: const Settings().accent).at(2.0);
      final idle = style.surfaces.consoleCard(focused: false).border!;
      final focused = style.surfaces.consoleCard(focused: true).border!;
      expect(idle.dimensions, focused.dimensions);
      for (final t in [0.0, 0.25, 0.5, 0.75, 1.0]) {
        final mid = ShapeBorder.lerp(idle, focused, t)!;
        expect(mid.dimensions, idle.dimensions);
        final back = ShapeBorder.lerp(focused, idle, t)!;
        expect(back.dimensions, idle.dimensions);
      }
    });
  });
}
