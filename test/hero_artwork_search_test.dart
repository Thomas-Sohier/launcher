import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/features/artwork_search/application/artwork_search_port.dart';
import 'package:switch_launcher/src/features/artwork_search/application/artwork_search_provider.dart';
import 'package:switch_launcher/src/features/artwork_search/application/game_metadata_store.dart';
import 'package:switch_launcher/src/features/artwork_search/application/online_artwork_search.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_candidate.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_search_state.dart';
import 'package:switch_launcher/src/features/artwork_search/models/game_metadata.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// Minimal valid PNG header accepted by `isValidArtworkBytes`.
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

class _FakeArtworkSearchPort implements ArtworkSearchPort {
  final List<String> coverQueries = [];
  final List<String> heroQueries = [];
  List<ArtworkCandidate> heroResults = const [];
  Uint8List? downloadBytes;

  @override
  Future<List<ArtworkCandidate>> search(
    String query, {
    String? steamGridDbApiKey,
  }) async {
    coverQueries.add(query);
    return const [];
  }

  @override
  Future<List<ArtworkCandidate>> searchHeroes(
    String query, {
    String? steamGridDbApiKey,
  }) async {
    heroQueries.add(query);
    return heroResults;
  }

  @override
  Future<GameMetadata?> fetchMetadata({
    int? steamAppId,
    int? steamGridDbId,
    String? title,
    String? steamGridDbApiKey,
    bool french = true,
  }) async => null;

  @override
  Future<Uri?> fetchHeroUrl({
    int? steamAppId,
    int? steamGridDbId,
    String? steamGridDbApiKey,
  }) async => null;

  @override
  Future<Uint8List?> download(Uri url) async => downloadBytes;
}

void main() {
  group('OnlineArtworkSearch.searchHeroes', () {
    late HttpServer server;
    late Uri baseUri;
    String? receivedAuthHeader;
    final List<String> requestedPaths = [];

    setUp(() async {
      receivedAuthHeader = null;
      requestedPaths.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      baseUri = Uri.parse('http://127.0.0.1:${server.port}');
      server.listen((request) async {
        final path = request.uri.path;
        requestedPaths.add('${request.uri.path}?${request.uri.query}');
        if (path == '/api/storesearch/') {
          request.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'items': [
                  {'id': 480490, 'name': 'Prey'},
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
        } else if (path == '/api/v2/heroes/game/999') {
          request.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'success': true,
                'data': [
                  {
                    'id': 77,
                    'url': '$baseUri/sgdb/hero_77.png',
                    'thumb': '$baseUri/sgdb/hero_77_thumb.png',
                    'width': 1920,
                    'height': 620,
                  },
                ],
              }),
            );
        } else if (path == '/api/v2/heroes/steam/480490') {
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
                  {
                    'id': 88,
                    'url': '$baseUri/sgdb/hero_88.png',
                    'thumb': '$baseUri/sgdb/hero_88_thumb.png',
                    'width': 1920,
                    'height': 620,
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
                  'data': {'name': 'Prey'},
                },
              }),
            );
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });
    });

    tearDown(() => server.close(force: true));

    test(
      'returns Steam CDN library_hero.jpg for text search without API key',
      () async {
        final search = OnlineArtworkSearch(
          steamStoreBase: baseUri,
          steamGridDbBase: baseUri,
          steamCdnBase: baseUri,
        );
        final results = await search.searchHeroes('Prey');
        expect(receivedAuthHeader, isNull);
        expect(results, hasLength(1));
        expect(results.single.provider, ArtworkProviderKind.steamStore);
        expect(
          results.single.imageUrl.path,
          '/steam/apps/480490/library_hero.jpg',
        );
        expect(results.single.steamAppId, 480490);
      },
    );

    test(
      'combines SteamGridDB heroes (limit=12) and Steam CDN hero with API key',
      () async {
        final search = OnlineArtworkSearch(
          steamStoreBase: baseUri,
          steamGridDbBase: baseUri,
          steamCdnBase: baseUri,
        );
        final results = await search.searchHeroes(
          'Prey',
          steamGridDbApiKey: 'key-hero',
        );
        expect(receivedAuthHeader, 'Bearer key-hero');
        expect(results, hasLength(2));
        expect(results.first.provider, ArtworkProviderKind.steamGridDb);
        expect(results.first.imageUrl.path, '/sgdb/hero_77.png');
        expect(results.last.provider, ArtworkProviderKind.steamStore);
        expect(
          results.last.imageUrl.path,
          '/steam/apps/480490/library_hero.jpg',
        );
        expect(requestedPaths, contains('/api/v2/heroes/game/999?limit=12'));
      },
    );

    test('supports direct Steam ID and sgdb ID hero search', () async {
      final search = OnlineArtworkSearch(
        steamStoreBase: baseUri,
        steamGridDbBase: baseUri,
        steamCdnBase: baseUri,
      );

      final bySteam = await search.searchHeroes(
        'steam:480490',
        steamGridDbApiKey: 'key-hero',
      );
      expect(bySteam, hasLength(2));
      expect(bySteam.first.imageUrl.path, '/sgdb/hero_88.png');
      expect(bySteam.last.imageUrl.path, '/steam/apps/480490/library_hero.jpg');
      expect(requestedPaths, contains('/api/v2/heroes/steam/480490?limit=12'));

      final bySgdb = await search.searchHeroes(
        'sgdb:999',
        steamGridDbApiKey: 'key-hero',
      );
      expect(bySgdb, hasLength(1));
      expect(bySgdb.single.steamGridDbId, 999);
      expect(bySgdb.single.imageUrl.path, '/sgdb/hero_77.png');
    });
  });

  group('ArtworkSearchController hero flow', () {
    late Directory tempDir;
    late _FakeArtworkSearchPort fakePort;
    late MemoryGameMetadataStore metadataStore;
    late ProviderContainer container;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('hero_search_test_');
      fakePort = _FakeArtworkSearchPort()
        ..downloadBytes = _validPng
        ..heroResults = [
          ArtworkCandidate(
            id: 'sgdb:77',
            title: 'Prey',
            thumbnailUrl: Uri.parse('https://example.test/hero_thumb.png'),
            imageUrl: Uri.parse('https://example.test/hero.png'),
            provider: ArtworkProviderKind.steamGridDb,
            steamAppId: 480490,
            steamGridDbId: 999,
            width: 1920,
            height: 620,
          ),
        ];
      metadataStore = MemoryGameMetadataStore({
        'steam:480490': const GameMetadata(
          title: 'Prey',
          summary: 'Sci-fi thriller',
          genres: ['Action'],
          releaseYear: 2017,
          steamAppId: 480490,
        ),
      });
      container = ProviderContainer(
        overrides: [
          artworkSearchPortProvider.overrideWithValue(fakePort),
          gameMetadataStoreProvider.overrideWithValue(metadataStore),
          configLoaderProvider.overrideWithValue(
            ConfigLoader(explicitPath: p.join(tempDir.path, 'config.toml')),
          ),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('openHero searches heroes, applySelected caches in heroes/ and '
        'preserves metadata, clearHero removes heroPath', () async {
      final controller = container.read(artworkSearchControllerProvider);
      const target = ArtworkSearchTarget(
        catalogId: 'steam:480490',
        title: 'Prey',
      );

      controller.openHero(target);
      await Future<void>.delayed(Duration.zero);

      final modal = container.read(artworkSearchModalProvider);
      expect(modal, isNotNull);
      expect(modal!.kind, ArtworkKind.hero);
      expect(modal.status, ArtworkSearchStatus.ready);
      expect(modal.results, hasLength(1));
      expect(fakePort.heroQueries, ['steam:480490']);
      expect(fakePort.coverQueries, isEmpty);

      // Edit query preserves ArtworkKind.hero.
      final editFuture = controller.editQuery();
      await Future<void>.delayed(Duration.zero);
      container.read(textEntryProvider.notifier)
        ..insertText(' 2017')
        ..submit();
      await editFuture;

      final afterEdit = container.read(artworkSearchModalProvider);
      expect(afterEdit?.kind, ArtworkKind.hero);
      expect(afterEdit?.query, 'steam:480490 2017');
      expect(fakePort.heroQueries, ['steam:480490', 'steam:480490 2017']);
      expect(fakePort.coverQueries, isEmpty);

      // Apply selected hero.
      await controller.applySelected();

      expect(container.read(artworkSearchModalProvider), isNull);
      final updatedMeta = (await container.read(
        gameMetadataProvider.future,
      ))['steam:480490'];
      expect(updatedMeta, isNotNull);
      expect(updatedMeta!.summary, 'Sci-fi thriller');
      expect(updatedMeta.releaseYear, 2017);
      expect(updatedMeta.heroPath, isNotNull);
      expect(p.dirname(updatedMeta.heroPath!), p.join(tempDir.path, 'heroes'));
      expect(File(updatedMeta.heroPath!).existsSync(), isTrue);
      expect(container.read(toastProvider)?.message, isNotEmpty);

      // Clear hero removes heroPath while keeping metadata fields.
      await controller.clearHero('steam:480490');
      final clearedMeta = (await container.read(
        gameMetadataProvider.future,
      ))['steam:480490'];
      expect(clearedMeta, isNotNull);
      expect(clearedMeta!.heroPath, isNull);
      expect(clearedMeta.summary, 'Sci-fi thriller');
      expect(clearedMeta.releaseYear, 2017);
      expect(container.read(toastProvider)?.message, isNotEmpty);
    });
  });
}
