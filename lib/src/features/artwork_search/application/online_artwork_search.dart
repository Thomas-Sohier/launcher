import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:switch_launcher/src/features/artwork_search/application/artwork_search_port.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_candidate.dart';
import 'package:switch_launcher/src/features/artwork_search/models/game_metadata.dart';
import 'package:switch_launcher/src/shared/assets/image_bytes.dart';

/// Parsed search input: either a direct external ID or a free-text title.
sealed class ParsedArtworkQuery {
  const ParsedArtworkQuery();
}

final class SteamIdQuery extends ParsedArtworkQuery {
  const SteamIdQuery(this.appId);
  final int appId;
}

final class SteamGridDbIdQuery extends ParsedArtworkQuery {
  const SteamGridDbIdQuery(this.gameId);
  final int gameId;
}

final class TextArtworkQuery extends ParsedArtworkQuery {
  const TextArtworkQuery(this.term);
  final String term;
}

/// Parses a user query:
/// - `steam:480490` or `480490` -> [SteamIdQuery]
/// - `sgdb:12345` -> [SteamGridDbIdQuery]
/// - anything else -> [TextArtworkQuery]
ParsedArtworkQuery parseArtworkQuery(String raw) {
  final trimmed = raw.trim();
  final steamMatch = RegExp(
    r'^(?:steam:)?(\d{3,10})$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (steamMatch != null) {
    final id = int.tryParse(steamMatch.group(1)!);
    if (id != null && id > 0) return SteamIdQuery(id);
  }
  final sgdbMatch = RegExp(
    r'^sgdb:(\d{1,10})$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (sgdbMatch != null) {
    final id = int.tryParse(sgdbMatch.group(1)!);
    if (id != null && id > 0) return SteamGridDbIdQuery(id);
  }
  return TextArtworkQuery(trimmed);
}

/// Online cover & metadata search combining SteamGridDB (when an API key is
/// configured) and the keyless Steam Store API.
class OnlineArtworkSearch implements ArtworkSearchPort {
  OnlineArtworkSearch({
    HttpClient Function()? clientFactory,
    Uri? steamStoreBase,
    Uri? steamGridDbBase,
    Uri? steamCdnBase,
    this.timeout = const Duration(seconds: 8),
  }) : _clientFactory = clientFactory ?? HttpClient.new,
       _steamStoreBase =
           steamStoreBase ?? Uri.parse('https://store.steampowered.com'),
       _steamGridDbBase =
           steamGridDbBase ?? Uri.parse('https://www.steamgriddb.com'),
       _steamCdnBase =
           steamCdnBase ?? Uri.parse('https://cdn.cloudflare.steamstatic.com');

  final HttpClient Function() _clientFactory;
  final Uri _steamStoreBase;
  final Uri _steamGridDbBase;
  final Uri _steamCdnBase;
  final Duration timeout;

  static const _userAgent = 'switch-launcher/0.4';
  static const _maxSteamResults = 12;
  static const _maxSteamGridGames = 3;
  static const _maxSteamGridPerGame = 8;
  static const _maxSteamGridHeroes = 12;

  @override
  Future<List<ArtworkCandidate>> search(
    String query, {
    String? steamGridDbApiKey,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    final apiKey = steamGridDbApiKey?.trim() ?? '';
    final parsed = parseArtworkQuery(trimmed);
    final futures = <Future<List<ArtworkCandidate>>>[
      switch (parsed) {
        SteamIdQuery(:final appId) => _searchBySteamId(appId, apiKey: apiKey),
        SteamGridDbIdQuery(:final gameId) when apiKey.isNotEmpty =>
          _fetchSteamGridGrids(gameId, 'SGDB #$gameId', apiKey),
        SteamGridDbIdQuery() => Future.value(const []),
        TextArtworkQuery(:final term) => _searchByText(term, apiKey: apiKey),
      },
    ];

    final settled = await Future.wait(futures);
    return settled.expand((e) => e).toList(growable: false);
  }

  @override
  Future<List<ArtworkCandidate>> searchHeroes(
    String query, {
    String? steamGridDbApiKey,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    final apiKey = steamGridDbApiKey?.trim() ?? '';
    final parsed = parseArtworkQuery(trimmed);
    return switch (parsed) {
      SteamIdQuery(:final appId) => _searchHeroesBySteamId(
        appId,
        apiKey: apiKey,
      ),
      SteamGridDbIdQuery(:final gameId) when apiKey.isNotEmpty =>
        _fetchSteamGridHeroes(gameId, 'SGDB #$gameId', apiKey),
      SteamGridDbIdQuery() => Future.value(const []),
      TextArtworkQuery(:final term) => _searchHeroesByText(
        term,
        apiKey: apiKey,
      ),
    };
  }

  Future<List<ArtworkCandidate>> _searchHeroesByText(
    String term, {
    required String apiKey,
  }) async {
    final futures = <Future<List<ArtworkCandidate>>>[
      if (apiKey.isNotEmpty) _searchSteamGridDbHeroes(term, apiKey),
      _searchSteamStoreHeroes(term),
    ];
    return _combineSettled(futures);
  }

  Future<List<ArtworkCandidate>> _searchHeroesBySteamId(
    int appId, {
    required String apiKey,
  }) async {
    final futures = <Future<List<ArtworkCandidate>>>[
      if (apiKey.isNotEmpty) _fetchSteamGridHeroesBySteamId(appId, apiKey),
      _singleSteamHeroCandidate(appId),
    ];
    return _combineSettled(futures);
  }

  Future<List<ArtworkCandidate>> _searchByText(
    String term, {
    required String apiKey,
  }) async {
    final futures = <Future<List<ArtworkCandidate>>>[
      if (apiKey.isNotEmpty) _searchSteamGridDb(term, apiKey),
      _searchSteamStore(term),
    ];
    return _combineSettled(futures);
  }

  Future<List<ArtworkCandidate>> _searchBySteamId(
    int appId, {
    required String apiKey,
  }) async {
    final futures = <Future<List<ArtworkCandidate>>>[
      if (apiKey.isNotEmpty) _fetchSteamGridBySteamId(appId, apiKey),
      _singleSteamCandidate(appId),
    ];
    return _combineSettled(futures);
  }

  Future<List<ArtworkCandidate>> _combineSettled(
    List<Future<List<ArtworkCandidate>>> futures,
  ) async {
    final settled = await Future.wait(
      futures.map((f) async {
        try {
          return (items: await f, error: null as Object?);
        } catch (error) {
          return (items: const <ArtworkCandidate>[], error: error);
        }
      }),
    );

    final combined = <ArtworkCandidate>[];
    final seenUrls = <String>{};
    Object? firstError;
    for (final result in settled) {
      firstError ??= result.error;
      for (final item in result.items) {
        if (seenUrls.add(item.imageUrl.toString())) {
          combined.add(item);
        }
      }
    }

    if (combined.isEmpty && firstError != null) {
      Error.throwWithStackTrace(firstError, StackTrace.current);
    }
    return combined;
  }

  @override
  Future<GameMetadata?> fetchMetadata({
    int? steamAppId,
    int? steamGridDbId,
    String? title,
    String? steamGridDbApiKey,
    bool french = true,
  }) async {
    var resolvedSteamId = steamAppId;
    if (resolvedSteamId == null && title != null && title.trim().isNotEmpty) {
      try {
        final matches = await _searchSteamStore(title.trim());
        resolvedSteamId = matches.firstOrNull?.steamAppId;
      } catch (_) {
        resolvedSteamId = null;
      }
    }
    if (resolvedSteamId == null) {
      if (title == null || title.trim().isEmpty) return null;
      return GameMetadata(
        title: title.trim(),
        steamGridDbId: steamGridDbId,
        fetchedAt: DateTime.now().toUtc(),
      );
    }
    final steamMeta = await _fetchSteamAppDetails(
      resolvedSteamId,
      french: french,
    );
    if (steamMeta == null) return null;
    return steamMeta.copyWith(steamGridDbId: steamGridDbId);
  }

  @override
  Future<Uri?> fetchHeroUrl({
    int? steamAppId,
    int? steamGridDbId,
    String? steamGridDbApiKey,
  }) async {
    final apiKey = steamGridDbApiKey?.trim() ?? '';
    if (apiKey.isNotEmpty) {
      final path = steamGridDbId != null
          ? '/api/v2/heroes/game/$steamGridDbId'
          : steamAppId != null
          ? '/api/v2/heroes/steam/$steamAppId'
          : null;
      if (path != null) {
        try {
          final payload = await _getJson(
            _steamGridDbBase.replace(
              path: path,
              queryParameters: {'limit': '1'},
            ),
            headers: {HttpHeaders.authorizationHeader: 'Bearer $apiKey'},
          );
          final data = payload is Map<String, dynamic> ? payload['data'] : null;
          if (data is List && data.isNotEmpty && data.first is Map) {
            final url = (data.first as Map)['url'];
            if (url is String && url.isNotEmpty) {
              final parsed = Uri.tryParse(url);
              if (parsed != null) return parsed;
            }
          }
        } catch (_) {
          // Fall through to Steam CDN hero.
        }
      }
    }
    if (steamAppId != null) {
      return _steamCdnBase.replace(
        path: '/steam/apps/$steamAppId/library_hero.jpg',
      );
    }
    return null;
  }

  @override
  Future<Uint8List?> download(Uri url) async {
    final client = _clientFactory()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(url).timeout(timeout);
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      final response = await request.close().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        return null;
      }
      if (response.contentLength > maxArtworkBytes) {
        await response.drain<void>();
        return null;
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(timeout)) {
        if (builder.length + chunk.length > maxArtworkBytes) {
          return null;
        }
        builder.add(chunk);
      }
      final bytes = builder.takeBytes();
      return isValidArtworkBytes(bytes) ? bytes : null;
    } finally {
      client.close(force: true);
    }
  }

  Future<List<ArtworkCandidate>> _singleSteamCandidate(int appId) async {
    final name = await _resolveSteamTitle(appId);
    return [_steamCandidate(appId, name)];
  }

  Future<List<ArtworkCandidate>> _singleSteamHeroCandidate(int appId) async {
    final name = await _resolveSteamTitle(appId);
    return [_steamHeroCandidate(appId, name)];
  }

  Future<String> _resolveSteamTitle(int appId) async {
    try {
      final details = await _fetchSteamAppDetails(appId, french: true);
      if (details != null) return details.title;
    } catch (_) {
      // Keep fallback name; CDN artwork may still exist.
    }
    return 'Steam #$appId';
  }

  ArtworkCandidate _steamCandidate(int id, String name) => ArtworkCandidate(
    id: 'steam:$id',
    title: name,
    thumbnailUrl: _steamCdnBase.replace(
      path: '/steam/apps/$id/library_600x900.jpg',
    ),
    imageUrl: _steamCdnBase.replace(
      path: '/steam/apps/$id/library_600x900_2x.jpg',
    ),
    fallbackImageUrl: _steamCdnBase.replace(path: '/steam/apps/$id/header.jpg'),
    provider: ArtworkProviderKind.steamStore,
    steamAppId: id,
    width: 600,
    height: 900,
  );

  ArtworkCandidate _steamHeroCandidate(int id, String name) => ArtworkCandidate(
    id: 'steam-hero:$id',
    title: name,
    thumbnailUrl: _steamCdnBase.replace(
      path: '/steam/apps/$id/library_hero.jpg',
    ),
    imageUrl: _steamCdnBase.replace(path: '/steam/apps/$id/library_hero.jpg'),
    fallbackImageUrl: _steamCdnBase.replace(path: '/steam/apps/$id/header.jpg'),
    provider: ArtworkProviderKind.steamStore,
    steamAppId: id,
    width: 1920,
    height: 620,
  );

  Future<List<ArtworkCandidate>> _searchSteamStore(String query) async {
    final matches = await _searchSteamStoreEntries(query);
    return [for (final (:id, :name) in matches) _steamCandidate(id, name)];
  }

  Future<List<ArtworkCandidate>> _searchSteamStoreHeroes(String query) async {
    final matches = await _searchSteamStoreEntries(query);
    return [for (final (:id, :name) in matches) _steamHeroCandidate(id, name)];
  }

  Future<List<({int id, String name})>> _searchSteamStoreEntries(
    String query,
  ) async {
    final uri = _steamStoreBase.replace(
      path: '/api/storesearch/',
      queryParameters: {'term': query, 'l': 'english', 'cc': 'US'},
    );
    final payload = await _getJson(uri);
    final rawItems = payload is Map<String, dynamic> ? payload['items'] : null;
    if (rawItems is! List) return const [];

    final results = <({int id, String name})>[];
    for (final entry in rawItems.take(_maxSteamResults)) {
      if (entry is! Map<String, dynamic>) continue;
      final id = entry['id'];
      final name = entry['name'];
      if (id is! int || name is! String || name.trim().isEmpty) continue;
      results.add((id: id, name: name.trim()));
    }
    return results;
  }

  Future<GameMetadata?> _fetchSteamAppDetails(
    int appId, {
    required bool french,
  }) async {
    final uri = _steamStoreBase.replace(
      path: '/api/appdetails',
      queryParameters: {'appids': '$appId', 'l': french ? 'french' : 'english'},
    );
    final payload = await _getJson(uri);
    if (payload is! Map<String, dynamic>) return null;
    final entry = payload['$appId'];
    if (entry is! Map<String, dynamic> || entry['success'] != true) return null;
    final data = entry['data'];
    if (data is! Map<String, dynamic>) return null;
    final name = data['name'];
    if (name is! String || name.trim().isEmpty) return null;

    final rawSummary = data['short_description'];
    final summary = rawSummary is String && rawSummary.trim().isNotEmpty
        ? _stripHtml(rawSummary.trim())
        : null;

    final genres = <String>[];
    if (data['genres'] case final List<dynamic> rawGenres) {
      for (final g in rawGenres) {
        if (g is Map<dynamic, dynamic> && g['description'] is String) {
          final desc = (g['description'] as String).trim();
          if (desc.isNotEmpty) genres.add(desc);
        }
      }
    }

    List<String> strings(Object? raw) => raw is List
        ? [
            for (final item in raw.whereType<String>())
              if (item.trim().isNotEmpty) item.trim(),
          ]
        : const [];

    int? releaseYear;
    if (data['release_date'] case final Map<dynamic, dynamic> rd) {
      final dateStr = rd['date'];
      if (dateStr is String) {
        final match = RegExp(r'\b(19|20)\d{2}\b').firstMatch(dateStr);
        if (match != null) releaseYear = int.tryParse(match.group(0)!);
      }
    }

    int? metacritic;
    if (data['metacritic'] case final Map<dynamic, dynamic> mc) {
      if (mc['score'] is int) metacritic = mc['score'] as int;
    }

    final controller = data['controller_support'] is String
        ? (data['controller_support'] as String).trim()
        : null;

    return GameMetadata(
      title: name.trim(),
      summary: summary,
      genres: List.unmodifiable(genres),
      developers: List.unmodifiable(strings(data['developers'])),
      publishers: List.unmodifiable(strings(data['publishers'])),
      releaseYear: releaseYear,
      metacriticScore: metacritic,
      controllerSupport: controller?.isNotEmpty == true ? controller : null,
      steamAppId: appId,
      fetchedAt: DateTime.now().toUtc(),
    );
  }

  static String _stripHtml(String raw) => raw
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&quot;', '"')
      .replaceAll('&amp;', '&')
      .replaceAll('&apos;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  Future<List<(int, String, int?)>> _autocompleteSteamGridDb(
    String query,
    String apiKey,
  ) async {
    final encoded = Uri.encodeComponent(query);
    final searchUri = _steamGridDbBase.replace(
      path: '/api/v2/search/autocomplete/$encoded',
    );
    final headers = {HttpHeaders.authorizationHeader: 'Bearer $apiKey'};
    final payload = await _getJson(searchUri, headers: headers);
    final games = payload is Map<String, dynamic> ? payload['data'] : null;
    if (games is! List || games.isEmpty) return const [];

    final matchedGames = <(int, String, int?)>[];
    for (final game in games.take(_maxSteamGridGames)) {
      if (game is! Map<String, dynamic>) continue;
      final id = game['id'];
      final name = game['name'];
      final rawRelease = game['release_date'];
      final releaseYear = rawRelease is int && rawRelease > 0
          ? DateTime.fromMillisecondsSinceEpoch(
              rawRelease * 1000,
              isUtc: true,
            ).year
          : null;
      if (id is int && name is String && name.trim().isNotEmpty) {
        matchedGames.add((id, name.trim(), releaseYear));
      }
    }
    return matchedGames;
  }

  Future<List<ArtworkCandidate>> _searchSteamGridDb(
    String query,
    String apiKey,
  ) async {
    final matchedGames = await _autocompleteSteamGridDb(query, apiKey);
    if (matchedGames.isEmpty) return const [];

    final gridBatches = await Future.wait(
      matchedGames.map(
        (match) => _fetchSteamGridGrids(
          match.$1,
          match.$2,
          apiKey,
          releaseYear: match.$3,
        ),
      ),
    );
    return [for (final batch in gridBatches) ...batch];
  }

  Future<List<ArtworkCandidate>> _searchSteamGridDbHeroes(
    String query,
    String apiKey,
  ) async {
    final matchedGames = await _autocompleteSteamGridDb(query, apiKey);
    if (matchedGames.isEmpty) return const [];

    final heroBatches = await Future.wait(
      matchedGames.map(
        (match) => _fetchSteamGridHeroes(
          match.$1,
          match.$2,
          apiKey,
          releaseYear: match.$3,
        ),
      ),
    );
    return [for (final batch in heroBatches) ...batch];
  }

  Future<List<ArtworkCandidate>> _fetchSteamGridHeroesBySteamId(
    int appId,
    String apiKey,
  ) async {
    final headers = {HttpHeaders.authorizationHeader: 'Bearer $apiKey'};
    final heroesUri = _steamGridDbBase.replace(
      path: '/api/v2/heroes/steam/$appId',
      queryParameters: {'limit': '$_maxSteamGridHeroes'},
    );
    try {
      final heroesPayload = await _getJson(heroesUri, headers: headers);
      return _parseSteamGridItems(
        heroesPayload,
        fallbackTitle: 'Steam #$appId',
        steamAppId: appId,
      );
    } catch (_) {
      return const [];
    }
  }

  Future<List<ArtworkCandidate>> _fetchSteamGridHeroes(
    int gameId,
    String gameName,
    String apiKey, {
    int? releaseYear,
  }) async {
    final headers = {HttpHeaders.authorizationHeader: 'Bearer $apiKey'};
    final heroesUri = _steamGridDbBase.replace(
      path: '/api/v2/heroes/game/$gameId',
      queryParameters: {'limit': '$_maxSteamGridHeroes'},
    );
    try {
      final heroesPayload = await _getJson(heroesUri, headers: headers);
      return _parseSteamGridItems(
        heroesPayload,
        fallbackTitle: gameName,
        steamGridDbId: gameId,
        releaseYear: releaseYear,
      );
    } catch (_) {
      return const [];
    }
  }

  Future<List<ArtworkCandidate>> _fetchSteamGridBySteamId(
    int appId,
    String apiKey,
  ) async {
    final headers = {HttpHeaders.authorizationHeader: 'Bearer $apiKey'};
    final gridsUri = _steamGridDbBase.replace(
      path: '/api/v2/grids/steam/$appId',
      queryParameters: {'limit': '$_maxSteamGridPerGame'},
    );
    try {
      final gridsPayload = await _getJson(gridsUri, headers: headers);
      return _parseSteamGridItems(
        gridsPayload,
        fallbackTitle: 'Steam #$appId',
        steamAppId: appId,
      );
    } catch (_) {
      return const [];
    }
  }

  Future<List<ArtworkCandidate>> _fetchSteamGridGrids(
    int gameId,
    String gameName,
    String apiKey, {
    int? releaseYear,
  }) async {
    final headers = {HttpHeaders.authorizationHeader: 'Bearer $apiKey'};
    final gridsUri = _steamGridDbBase.replace(
      path: '/api/v2/grids/game/$gameId',
      queryParameters: {'limit': '$_maxSteamGridPerGame'},
    );
    try {
      final gridsPayload = await _getJson(gridsUri, headers: headers);
      return _parseSteamGridItems(
        gridsPayload,
        fallbackTitle: gameName,
        steamGridDbId: gameId,
        releaseYear: releaseYear,
      );
    } catch (_) {
      return const [];
    }
  }

  List<ArtworkCandidate> _parseSteamGridItems(
    Object? gridsPayload, {
    required String fallbackTitle,
    int? steamAppId,
    int? steamGridDbId,
    int? releaseYear,
  }) {
    final data = gridsPayload is Map<String, dynamic>
        ? gridsPayload['data']
        : null;
    if (data is! List) return const [];
    final items = <ArtworkCandidate>[];
    for (final raw in data) {
      if (raw is! Map<String, dynamic>) continue;
      final gridId = raw['id'];
      final urlRaw = raw['url'];
      final thumbRaw = raw['thumb'];
      if (urlRaw is! String || urlRaw.isEmpty) continue;
      final imageUrl = Uri.tryParse(urlRaw);
      final thumbUrl = Uri.tryParse(
        thumbRaw is String && thumbRaw.isNotEmpty ? thumbRaw : urlRaw,
      );
      if (imageUrl == null || thumbUrl == null) continue;
      items.add(
        ArtworkCandidate(
          id: 'sgdb:${gridId ?? urlRaw.hashCode}',
          title: fallbackTitle,
          thumbnailUrl: thumbUrl,
          imageUrl: imageUrl,
          provider: ArtworkProviderKind.steamGridDb,
          steamAppId: steamAppId,
          steamGridDbId: steamGridDbId,
          releaseYear: releaseYear,
          width: raw['width'] is int ? raw['width'] as int : null,
          height: raw['height'] is int ? raw['height'] as int : null,
        ),
      );
    }
    return items;
  }

  Future<Object?> _getJson(Uri uri, {Map<String, String>? headers}) async {
    final client = _clientFactory()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (headers != null) {
        headers.forEach(request.headers.set);
      }
      final response = await request.close().timeout(timeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}', uri: uri);
      }
      return jsonDecode(body);
    } finally {
      client.close(force: true);
    }
  }
}
