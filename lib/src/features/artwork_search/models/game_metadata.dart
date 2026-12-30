import 'package:flutter/foundation.dart';

/// Rich metadata fetched from online providers (Steam Store / SteamGridDB)
/// and persisted locally per catalogue node id (`game_metadata.json`).
@immutable
class GameMetadata {
  const GameMetadata({
    required this.title,
    this.summary,
    this.genres = const [],
    this.developers = const [],
    this.publishers = const [],
    this.releaseYear,
    this.metacriticScore,
    this.controllerSupport,
    this.steamAppId,
    this.steamGridDbId,
    this.heroPath,
    this.fetchedAt,
  });

  final String title;
  final String? summary;
  final List<String> genres;
  final List<String> developers;
  final List<String> publishers;
  final int? releaseYear;
  final int? metacriticScore;

  /// e.g. `'full'`, `'partial'`.
  final String? controllerSupport;
  final int? steamAppId;
  final int? steamGridDbId;

  /// Local path to a cached widescreen hero/banner image, if downloaded.
  final String? heroPath;
  final DateTime? fetchedAt;

  GameMetadata copyWith({
    String? title,
    String? summary,
    List<String>? genres,
    List<String>? developers,
    List<String>? publishers,
    int? releaseYear,
    int? metacriticScore,
    String? controllerSupport,
    int? steamAppId,
    int? steamGridDbId,
    String? heroPath,
    DateTime? fetchedAt,
  }) => GameMetadata(
    title: title ?? this.title,
    summary: summary ?? this.summary,
    genres: genres ?? this.genres,
    developers: developers ?? this.developers,
    publishers: publishers ?? this.publishers,
    releaseYear: releaseYear ?? this.releaseYear,
    metacriticScore: metacriticScore ?? this.metacriticScore,
    controllerSupport: controllerSupport ?? this.controllerSupport,
    steamAppId: steamAppId ?? this.steamAppId,
    steamGridDbId: steamGridDbId ?? this.steamGridDbId,
    heroPath: heroPath ?? this.heroPath,
    fetchedAt: fetchedAt ?? this.fetchedAt,
  );

  Map<String, Object?> toJson() => {
    'title': title,
    if (summary != null && summary!.isNotEmpty) 'summary': summary,
    if (genres.isNotEmpty) 'genres': genres,
    if (developers.isNotEmpty) 'developers': developers,
    if (publishers.isNotEmpty) 'publishers': publishers,
    if (releaseYear != null) 'releaseYear': releaseYear,
    if (metacriticScore != null) 'metacriticScore': metacriticScore,
    if (controllerSupport != null && controllerSupport!.isNotEmpty)
      'controllerSupport': controllerSupport,
    if (steamAppId != null) 'steamAppId': steamAppId,
    if (steamGridDbId != null) 'steamGridDbId': steamGridDbId,
    if (heroPath != null && heroPath!.isNotEmpty) 'heroPath': heroPath,
    if (fetchedAt != null) 'fetchedAt': fetchedAt!.toUtc().toIso8601String(),
  };

  static GameMetadata? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final title = raw['title'];
    if (title is! String || title.trim().isEmpty) return null;
    List<String> stringList(Object? value) => value is List
        ? List<String>.unmodifiable(
            value
                .whereType<String>()
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty),
          )
        : const [];
    String? nonEmpty(Object? value) =>
        value is String && value.trim().isNotEmpty ? value.trim() : null;
    return GameMetadata(
      title: title.trim(),
      summary: nonEmpty(raw['summary']),
      genres: stringList(raw['genres']),
      developers: stringList(raw['developers']),
      publishers: stringList(raw['publishers']),
      releaseYear: raw['releaseYear'] is int ? raw['releaseYear'] as int : null,
      metacriticScore: raw['metacriticScore'] is int
          ? raw['metacriticScore'] as int
          : null,
      controllerSupport: nonEmpty(raw['controllerSupport']),
      steamAppId: raw['steamAppId'] is int ? raw['steamAppId'] as int : null,
      steamGridDbId: raw['steamGridDbId'] is int
          ? raw['steamGridDbId'] as int
          : null,
      heroPath: nonEmpty(raw['heroPath']),
      fetchedAt: raw['fetchedAt'] is String
          ? DateTime.tryParse(raw['fetchedAt'] as String)
          : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GameMetadata &&
      other.title == title &&
      other.summary == summary &&
      listEquals(other.genres, genres) &&
      listEquals(other.developers, developers) &&
      listEquals(other.publishers, publishers) &&
      other.releaseYear == releaseYear &&
      other.metacriticScore == metacriticScore &&
      other.controllerSupport == controllerSupport &&
      other.steamAppId == steamAppId &&
      other.steamGridDbId == steamGridDbId &&
      other.heroPath == heroPath &&
      other.fetchedAt == fetchedAt;

  @override
  int get hashCode => Object.hash(
    title,
    summary,
    Object.hashAll(genres),
    Object.hashAll(developers),
    Object.hashAll(publishers),
    releaseYear,
    metacriticScore,
    controllerSupport,
    steamAppId,
    steamGridDbId,
    heroPath,
    fetchedAt,
  );
}
