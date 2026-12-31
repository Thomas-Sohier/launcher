import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/artwork_search/application/artwork_search_port.dart';
import 'package:switch_launcher/src/features/artwork_search/application/game_metadata_store.dart';
import 'package:switch_launcher/src/features/artwork_search/application/online_artwork_search.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_candidate.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_search_state.dart';
import 'package:switch_launcher/src/features/artwork_search/models/game_metadata.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/assets/artwork_cache.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// Online artwork search port; overridable in tests.
final artworkSearchPortProvider = Provider<ArtworkSearchPort>(
  (_) => OnlineArtworkSearch(),
);

/// Current artwork search modal, or `null` when another modal or none is open.
final artworkSearchModalProvider = modalSliceProvider<ArtworkSearchState>();

/// Live progress of the batch library metadata & cover sync (`null` when idle).
typedef LibrarySyncProgress = ({int done, int total, int updated});

final librarySyncProgressProvider =
    NotifierProvider<LibrarySyncNotifier, LibrarySyncProgress?>(
      LibrarySyncNotifier.new,
    );

class LibrarySyncNotifier extends Notifier<LibrarySyncProgress?> {
  @override
  LibrarySyncProgress? build() => null;

  void update(LibrarySyncProgress? next) => state = next;
}

/// Orchestrates opening the online cover search modal, querying providers by
/// title or direct ID, editing the search query via virtual keyboard, saving
/// the chosen cover, and enriching local `game_metadata.json`.
final artworkSearchControllerProvider = Provider<ArtworkSearchController>(
  ArtworkSearchController.new,
);

class ArtworkSearchController {
  ArtworkSearchController(this._ref);

  final Ref _ref;
  int _generation = 0;

  String _initialQueryFor(
    ArtworkSearchTarget target, {
    required String apiKey,
  }) {
    final existing = _ref.read(gameMetadataProvider).value?[target.catalogId];
    if (existing?.steamAppId case final steamId?) return 'steam:$steamId';
    if (apiKey.isNotEmpty) {
      if (existing?.steamGridDbId case final sgdbId?) return 'sgdb:$sgdbId';
    }
    if (RegExp(r'^steam:(\d+)$').hasMatch(target.catalogId)) {
      return target.catalogId;
    }
    if (existing?.steamGridDbId case final sgdbId?) return 'sgdb:$sgdbId';
    return target.title.trim();
  }

  /// Opens the cover search modal for [target]. Uses any configured provider
  /// ID (`steam:<appId>` or `sgdb:<gameId>`) from metadata or Steam catalogue
  /// IDs for zero-noise results; otherwise searches by title.
  void open(ArtworkSearchTarget target) {
    final apiKey = _ref.read(settingsProvider).sources.steamGridDbApiKey;
    final query = _initialQueryFor(target, apiKey: apiKey);
    _ref
        .read(modalProvider.notifier)
        .show(
          ArtworkSearchState(
            target: target,
            query: query,
            usingSteamGridDb: apiKey.isNotEmpty,
          ),
        );
    unawaited(_runSearch(query, apiKey: apiKey));
  }

  /// Opens the widescreen hero/background search modal for [target].
  void openHero(ArtworkSearchTarget target) {
    final apiKey = _ref.read(settingsProvider).sources.steamGridDbApiKey;
    final query = _initialQueryFor(target, apiKey: apiKey);
    _ref
        .read(modalProvider.notifier)
        .show(
          ArtworkSearchState(
            target: target,
            query: query,
            kind: ArtworkKind.hero,
            usingSteamGridDb: apiKey.isNotEmpty,
          ),
        );
    unawaited(_runSearch(query, apiKey: apiKey, kind: ArtworkKind.hero));
  }

  /// Removes the cached hero/background image path from metadata for
  /// [catalogId] while preserving all other metadata fields.
  Future<void> clearHero(String catalogId) async {
    final currentMap =
        _ref.read(gameMetadataProvider).value ??
        await _ref.read(gameMetadataProvider.future);
    if (!_ref.mounted) return;
    final existing = currentMap?[catalogId];
    if (existing != null && existing.heroPath != null) {
      await _ref
          .read(gameMetadataProvider.notifier)
          .put(
            catalogId,
            GameMetadata(
              title: existing.title,
              summary: existing.summary,
              genres: existing.genres,
              developers: existing.developers,
              publishers: existing.publishers,
              releaseYear: existing.releaseYear,
              metacriticScore: existing.metacriticScore,
              controllerSupport: existing.controllerSupport,
              steamAppId: existing.steamAppId,
              steamGridDbId: existing.steamGridDbId,
              fetchedAt: existing.fetchedAt,
            ),
          );
    }
    if (!_ref.mounted) return;
    _ref
        .read(toastProvider.notifier)
        .show(_ref.read(stringsProvider).text('Background removed'));
  }

  /// Opens the virtual keyboard first so the user can target a specific game
  /// title or provider ID (Steam AppID / `sgdb:ID`), then opens the cover
  /// search modal with those results.
  Future<void> openWithCustomQuery(ArtworkSearchTarget target) async {
    final strings = _ref.read(stringsProvider);
    final answer = await _ref
        .read(textEntryProvider.notifier)
        .open(
          TextEntryRequest(
            title: strings.text('Target a game (title or ID)'),
            placeholder: strings.text('Title, Steam ID or sgdb:ID'),
            initialText: target.title.trim(),
            maxLength: 80,
          ),
        );
    if (!_ref.mounted || answer == null) return;
    final query = answer.trim();
    if (query.isEmpty) return;
    final apiKey = _ref.read(settingsProvider).sources.steamGridDbApiKey;
    _ref
        .read(modalProvider.notifier)
        .show(
          ArtworkSearchState(
            target: target,
            query: query,
            usingSteamGridDb: apiKey.isNotEmpty,
          ),
        );
    await _runSearch(query, apiKey: apiKey);
  }

  /// Opens the virtual keyboard to refine the search query (title, Steam ID,
  /// or `sgdb:<id>`), then re-searches.
  Future<void> editQuery() async {
    final current = _ref.read(artworkSearchModalProvider);
    if (current == null || current.busy) return;
    final strings = _ref.read(stringsProvider);
    final answer = await _ref
        .read(textEntryProvider.notifier)
        .open(
          TextEntryRequest(
            title: strings.text(
              current.kind == ArtworkKind.hero
                  ? 'Search background online'
                  : 'Search cover online',
            ),
            placeholder: strings.text('Title, Steam ID or sgdb:ID'),
            initialText: current.query,
            maxLength: 80,
          ),
        );
    if (!_ref.mounted || answer == null) return;
    final nextQuery = answer.trim();
    if (nextQuery.isEmpty) return;
    final latest = _ref.read(artworkSearchModalProvider);
    if (latest == null || latest.target != current.target) return;
    final apiKey = _ref.read(settingsProvider).sources.steamGridDbApiKey;
    _ref
        .read(modalProvider.notifier)
        .show(
          latest.copyWith(
            query: nextQuery,
            kind: current.kind,
            status: ArtworkSearchStatus.loading,
            results: const [],
            selectedIndex: 0,
            clearError: true,
            usingSteamGridDb: apiKey.isNotEmpty,
          ),
        );
    await _runSearch(nextQuery, apiKey: apiKey, kind: current.kind);
  }

  /// Downloads the currently highlighted candidate, stores it under the
  /// configuration's `covers/` or `heroes/` folder, and assigns it to the
  /// target app/game. For covers, also fetches & caches full game metadata +
  /// hero banner in the background.
  Future<void> applySelected() async {
    final current = _ref.read(artworkSearchModalProvider);
    final candidate = current?.selectedCandidate;
    if (current == null || candidate == null || current.busy) return;

    final isHero = current.kind == ArtworkKind.hero;
    final strings = _ref.read(stringsProvider);
    _ref
        .read(modalProvider.notifier)
        .show(
          current.copyWith(
            status: ArtworkSearchStatus.downloading,
            clearError: true,
          ),
        );

    final port = _ref.read(artworkSearchPortProvider);
    Uint8List? bytes;
    try {
      bytes = await port.download(candidate.imageUrl);
      if (bytes == null && candidate.fallbackImageUrl != null) {
        bytes = await port.download(candidate.fallbackImageUrl!);
      }
      bytes ??= await port.download(candidate.thumbnailUrl);
    } catch (_) {
      bytes = null;
    }
    if (!_ref.mounted) return;

    if (bytes == null) {
      final latest = _ref.read(artworkSearchModalProvider);
      if (latest != null && latest.target == current.target) {
        _ref
            .read(modalProvider.notifier)
            .show(latest.copyWith(status: ArtworkSearchStatus.ready));
      }
      _ref
          .read(toastProvider.notifier)
          .error(
            strings.text(
              isHero
                  ? 'Could not download the background'
                  : 'Could not download the cover',
            ),
          );
      return;
    }

    final configDir = p.dirname(_ref.read(configLoaderProvider).configPath);
    final cacheDir = p.join(configDir, isHero ? 'heroes' : 'covers');
    final savedPath = await cacheArtworkBytes(cacheDir, bytes);
    if (!_ref.mounted) return;

    if (savedPath == null) {
      final latest = _ref.read(artworkSearchModalProvider);
      if (latest != null && latest.target == current.target) {
        _ref
            .read(modalProvider.notifier)
            .show(latest.copyWith(status: ArtworkSearchStatus.ready));
      }
      _ref
          .read(toastProvider.notifier)
          .error(
            strings.text(
              isHero
                  ? 'Could not save the background'
                  : 'Could not save the cover',
            ),
          );
      return;
    }

    if (isHero) {
      final currentMap =
          _ref.read(gameMetadataProvider).value ??
          await _ref.read(gameMetadataProvider.future);
      if (!_ref.mounted) return;
      final existing = currentMap?[current.target.catalogId];
      final updated = existing != null
          ? existing.copyWith(
              heroPath: savedPath,
              steamAppId: existing.steamAppId ?? candidate.steamAppId,
              steamGridDbId: existing.steamGridDbId ?? candidate.steamGridDbId,
            )
          : GameMetadata(
              title: current.target.title,
              steamAppId: candidate.steamAppId,
              steamGridDbId: candidate.steamGridDbId,
              heroPath: savedPath,
              fetchedAt: DateTime.now().toUtc(),
            );
      await _ref
          .read(gameMetadataProvider.notifier)
          .put(current.target.catalogId, updated);
      if (!_ref.mounted) return;
      if (_ref.read(artworkSearchModalProvider)?.target == current.target) {
        _ref.read(modalProvider.notifier).hide();
      }
      _ref
          .read(toastProvider.notifier)
          .show(strings.text('Background updated'));
      return;
    }

    final actions = _ref.read(settingsActionsProvider);
    await actions.setApplicationCover(
      catalogId: current.target.catalogId,
      manualEntryId: current.target.manualEntryId,
      path: savedPath,
    );
    if (!_ref.mounted) return;

    if (_ref.read(artworkSearchModalProvider)?.target == current.target) {
      _ref.read(modalProvider.notifier).hide();
    }

    // Fetch and store rich game metadata + hero banner in the background.
    unawaited(
      _enrichMetadata(
        catalogId: current.target.catalogId,
        candidate: candidate,
        heroesDir: p.join(configDir, 'heroes'),
      ),
    );
  }

  /// Opens the virtual keyboard to map a title directly to a Steam AppID
  /// (`480490` / `steam:480490`), SteamGridDB ID (`sgdb:12345`), or title,
  /// then fetches and stores its metadata and hero banner locally.
  Future<void> mapProviderId({
    required String catalogId,
    required String title,
  }) async {
    final strings = _ref.read(stringsProvider);
    final existing = _ref.read(gameMetadataProvider).value?[catalogId];
    final initial = existing?.steamAppId != null
        ? 'steam:${existing!.steamAppId}'
        : existing?.steamGridDbId != null
        ? 'sgdb:${existing!.steamGridDbId}'
        : RegExp(r'^steam:(\d+)$').hasMatch(catalogId)
        ? catalogId
        : title;
    final answer = await _ref
        .read(textEntryProvider.notifier)
        .open(
          TextEntryRequest(
            title: strings.text('Provider ID'),
            placeholder: strings.text('Title, Steam ID or sgdb:ID'),
            initialText: initial,
            maxLength: 80,
          ),
        );
    if (!_ref.mounted || answer == null) return;
    final trimmed = answer.trim();
    if (trimmed.isEmpty) return;

    final parsed = parseArtworkQuery(trimmed);
    final apiKey = _ref.read(settingsProvider).sources.steamGridDbApiKey;
    final isFrench = strings.isFrench;
    final port = _ref.read(artworkSearchPortProvider);

    int? steamAppId;
    int? steamGridDbId;
    String? searchTitle;
    switch (parsed) {
      case SteamIdQuery(:final appId):
        steamAppId = appId;
      case SteamGridDbIdQuery(:final gameId):
        steamGridDbId = gameId;
        searchTitle = title;
      case TextArtworkQuery(:final term):
        searchTitle = term;
    }

    try {
      final meta = await port.fetchMetadata(
        steamAppId: steamAppId,
        steamGridDbId: steamGridDbId,
        title: searchTitle,
        steamGridDbApiKey: apiKey,
        french: isFrench,
      );
      if (!_ref.mounted) return;
      if (meta == null) {
        _ref
            .read(toastProvider.notifier)
            .error(strings.text('No game info found'));
        return;
      }

      String? heroPath = existing?.heroPath;
      final configDir = p.dirname(_ref.read(configLoaderProvider).configPath);
      final heroUrl = await port.fetchHeroUrl(
        steamAppId: meta.steamAppId ?? steamAppId,
        steamGridDbId: meta.steamGridDbId ?? steamGridDbId,
        steamGridDbApiKey: apiKey,
      );
      if (heroUrl != null) {
        final heroBytes = await port.download(heroUrl);
        if (heroBytes != null) {
          heroPath = await cacheArtworkBytes(
            p.join(configDir, 'heroes'),
            heroBytes,
          );
        }
      }
      if (!_ref.mounted) return;
      await _ref
          .read(gameMetadataProvider.notifier)
          .put(catalogId, meta.copyWith(heroPath: heroPath));
      if (!_ref.mounted) return;
      _ref.read(toastProvider.notifier).show(strings.text('Game info updated'));
    } catch (_) {
      if (_ref.mounted) {
        _ref
            .read(toastProvider.notifier)
            .error(strings.text('Could not fetch game info'));
      }
    }
  }

  /// Synchronizes missing metadata, hero banners and covers for every entry
  /// in the launcher (manual + auto-detected) by Steam AppID or title.
  Future<void> syncLibrary() async {
    if (_ref.read(librarySyncProgressProvider) != null) return;
    final strings = _ref.read(stringsProvider);
    final manual = _ref.read(configProvider).value?.allEntries ?? const [];
    final detected = _ref.read(detectedApplicationsProvider);
    final existingMeta =
        _ref.read(gameMetadataProvider).value ?? const <String, dynamic>{};
    final customArtworks = _ref.read(settingsProvider).sources.customArtworks;

    final targets =
        <
          ({
            String catalogId,
            String title,
            String? manualEntryId,
            bool hasCover,
          })
        >[
          for (final entry in manual)
            (
              catalogId: manualCatalogId(entry.id),
              title: entry.title,
              manualEntryId: entry.id,
              hasCover: entry.icon != null && entry.icon!.isNotEmpty,
            ),
          for (final app in detected)
            (
              catalogId: app.id,
              title: app.title,
              manualEntryId: null,
              hasCover:
                  app.artwork != null || customArtworks.containsKey(app.id),
            ),
        ];

    if (targets.isEmpty) {
      _ref.read(toastProvider.notifier).show(strings.text('Nothing to sync'));
      return;
    }

    final syncNotifier = _ref.read(librarySyncProgressProvider.notifier);
    final port = _ref.read(artworkSearchPortProvider);
    final apiKey = _ref.read(settingsProvider).sources.steamGridDbApiKey;
    final isFrench = strings.isFrench;
    final configDir = p.dirname(_ref.read(configLoaderProvider).configPath);
    final coversDir = p.join(configDir, 'covers');
    final heroesDir = p.join(configDir, 'heroes');

    var done = 0;
    var updated = 0;
    syncNotifier.update((done: 0, total: targets.length, updated: 0));
    try {
      for (final target in targets) {
        if (!_ref.mounted) return;
        final currentMeta = existingMeta[target.catalogId];
        final needsMeta = currentMeta == null;
        final needsCover = !target.hasCover;
        if (needsMeta || needsCover) {
          try {
            final steamMatch = RegExp(
              r'^steam:(\d+)$',
            ).firstMatch(target.catalogId);
            int? steamAppId = steamMatch != null
                ? int.tryParse(steamMatch.group(1)!)
                : null;
            int? steamGridDbId;
            ArtworkCandidate? topCover;

            if (steamAppId == null) {
              final results = await port.search(
                target.title,
                steamGridDbApiKey: apiKey,
              );
              if (results.isNotEmpty) {
                topCover = results.first;
                steamAppId = results
                    .where((c) => c.steamAppId != null)
                    .firstOrNull
                    ?.steamAppId;
                steamGridDbId = results
                    .where((c) => c.steamGridDbId != null)
                    .firstOrNull
                    ?.steamGridDbId;
              }
            }

            var changed = false;
            if (needsCover && topCover != null) {
              var bytes = await port.download(topCover.imageUrl);
              if (bytes == null && topCover.fallbackImageUrl != null) {
                bytes = await port.download(topCover.fallbackImageUrl!);
              }
              bytes ??= await port.download(topCover.thumbnailUrl);
              if (bytes != null) {
                final saved = await cacheArtworkBytes(coversDir, bytes);
                if (saved != null && _ref.mounted) {
                  await _ref
                      .read(settingsActionsProvider)
                      .setApplicationCover(
                        catalogId: target.catalogId,
                        manualEntryId: target.manualEntryId,
                        path: saved,
                      );
                  changed = true;
                }
              }
            }

            if (needsMeta) {
              final meta = await port.fetchMetadata(
                steamAppId: steamAppId,
                steamGridDbId: steamGridDbId,
                title: target.title,
                steamGridDbApiKey: apiKey,
                french: isFrench,
              );
              if (meta != null && _ref.mounted) {
                String? heroPath;
                final heroUrl = await port.fetchHeroUrl(
                  steamAppId: meta.steamAppId ?? steamAppId,
                  steamGridDbId: meta.steamGridDbId ?? steamGridDbId,
                  steamGridDbApiKey: apiKey,
                );
                if (heroUrl != null) {
                  final heroBytes = await port.download(heroUrl);
                  if (heroBytes != null) {
                    heroPath = await cacheArtworkBytes(heroesDir, heroBytes);
                  }
                }
                if (_ref.mounted) {
                  await _ref
                      .read(gameMetadataProvider.notifier)
                      .put(target.catalogId, meta.copyWith(heroPath: heroPath));
                  changed = true;
                }
              }
            }
            if (changed) updated++;
          } catch (_) {
            // Isolate per-title errors so one failure never stops the batch.
          }
        }
        done++;
        if (_ref.mounted) {
          syncNotifier.update((
            done: done,
            total: targets.length,
            updated: updated,
          ));
        }
      }
    } finally {
      if (_ref.mounted) {
        syncNotifier.update(null);
        _ref
            .read(toastProvider.notifier)
            .show(
              updated > 0
                  ? '${strings.text('Library synced')} ($updated)'
                  : strings.text('Library already up to date'),
            );
      }
    }
  }

  Future<void> _enrichMetadata({
    required String catalogId,
    required ArtworkCandidate candidate,
    required String heroesDir,
  }) async {
    try {
      final apiKey = _ref.read(settingsProvider).sources.steamGridDbApiKey;
      final isFrench = _ref.read(stringsProvider).isFrench;
      final port = _ref.read(artworkSearchPortProvider);
      final meta = await port.fetchMetadata(
        steamAppId: candidate.steamAppId,
        steamGridDbId: candidate.steamGridDbId,
        title: candidate.title,
        steamGridDbApiKey: apiKey,
        french: isFrench,
      );
      if (!_ref.mounted || meta == null) return;

      String? heroPath;
      final heroUrl = await port.fetchHeroUrl(
        steamAppId: meta.steamAppId ?? candidate.steamAppId,
        steamGridDbId: meta.steamGridDbId ?? candidate.steamGridDbId,
        steamGridDbApiKey: apiKey,
      );
      if (heroUrl != null) {
        final heroBytes = await port.download(heroUrl);
        if (heroBytes != null) {
          heroPath = await cacheArtworkBytes(heroesDir, heroBytes);
        }
      }
      if (!_ref.mounted) return;
      await _ref
          .read(gameMetadataProvider.notifier)
          .put(catalogId, meta.copyWith(heroPath: heroPath));
    } catch (_) {
      // Metadata enrichment is best-effort and never interrupts cover apply.
    }
  }

  Future<void> _runSearch(
    String query, {
    required String apiKey,
    ArtworkKind kind = ArtworkKind.cover,
  }) async {
    final token = ++_generation;
    if (query.isEmpty) {
      _finishSearch(token, results: const []);
      return;
    }
    try {
      final port = _ref.read(artworkSearchPortProvider);
      final results = kind == ArtworkKind.hero
          ? await port.searchHeroes(query, steamGridDbApiKey: apiKey)
          : await port.search(query, steamGridDbApiKey: apiKey);
      _finishSearch(token, results: results);
    } catch (error) {
      _finishSearch(token, error: '$error');
    }
  }

  void _finishSearch(
    int token, {
    List<ArtworkCandidate>? results,
    String? error,
  }) {
    if (!_ref.mounted || token != _generation) return;
    final current = _ref.read(artworkSearchModalProvider);
    if (current == null) return;
    if (error != null) {
      _ref
          .read(modalProvider.notifier)
          .show(
            current.copyWith(
              status: ArtworkSearchStatus.error,
              results: const [],
              selectedIndex: 0,
              errorMessage: error,
            ),
          );
      return;
    }
    _ref
        .read(modalProvider.notifier)
        .show(
          current.copyWith(
            status: ArtworkSearchStatus.ready,
            results: results ?? const [],
            selectedIndex: 0,
            clearError: true,
          ),
        );
  }
}
