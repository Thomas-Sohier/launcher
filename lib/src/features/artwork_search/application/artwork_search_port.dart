import 'dart:typed_data';

import 'package:switch_launcher/src/features/artwork_search/models/artwork_candidate.dart';
import 'package:switch_launcher/src/features/artwork_search/models/game_metadata.dart';

/// Port for searching covers, downloading images, and fetching rich game
/// metadata from online providers.
abstract interface class ArtworkSearchPort {
  /// Searches online providers for cover images matching [query].
  /// Supports free text (`Hades`), Steam AppIDs (`480490` or `steam:480490`),
  /// and SteamGridDB IDs (`sgdb:12345`).
  Future<List<ArtworkCandidate>> search(
    String query, {
    String? steamGridDbApiKey,
  });

  /// Searches online providers for widescreen hero/background images matching
  /// [query]. Supports free text, Steam AppIDs, and SteamGridDB IDs.
  Future<List<ArtworkCandidate>> searchHeroes(
    String query, {
    String? steamGridDbApiKey,
  });

  /// Fetches rich game metadata (summary, genres, developer, release year,
  /// Metacritic, controller support) by external ID or title.
  Future<GameMetadata?> fetchMetadata({
    int? steamAppId,
    int? steamGridDbId,
    String? title,
    String? steamGridDbApiKey,
    bool french = true,
  });

  /// Resolves a widescreen hero/banner URL for a game, if available.
  Future<Uri?> fetchHeroUrl({
    int? steamAppId,
    int? steamGridDbId,
    String? steamGridDbApiKey,
  });

  /// Downloads raw image bytes from [url], or returns `null` when unavailable
  /// or invalid.
  Future<Uint8List?> download(Uri url);
}
