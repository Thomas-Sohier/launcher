import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_candidate.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// Which application receives the chosen cover image.
@immutable
class ArtworkSearchTarget {
  const ArtworkSearchTarget({
    required this.catalogId,
    required this.title,
    this.manualEntryId,
  });

  /// Full catalogue node id (e.g. `local:foo`, `steam:123`, `game:...`).
  final String catalogId;

  /// Display title used as the initial search query.
  final String title;

  /// Raw `config.toml` entry id when editing a manual application directly;
  /// `null` for auto-detected games stored in `settings.sources.customArtworks`.
  final String? manualEntryId;

  @override
  bool operator ==(Object other) =>
      other is ArtworkSearchTarget &&
      other.catalogId == catalogId &&
      other.title == title &&
      other.manualEntryId == manualEntryId;

  @override
  int get hashCode => Object.hash(catalogId, title, manualEntryId);
}

enum ArtworkKind { cover, hero }

enum ArtworkSearchStatus { loading, ready, downloading, error }

/// Modal state for searching and picking an online cover or hero image.
@immutable
class ArtworkSearchState implements LauncherModal {
  const ArtworkSearchState({
    required this.target,
    required this.query,
    this.kind = ArtworkKind.cover,
    this.status = ArtworkSearchStatus.loading,
    this.results = const [],
    this.selectedIndex = 0,
    this.errorMessage,
    this.usingSteamGridDb = false,
  });

  static const int gridColumns = 2;

  final ArtworkSearchTarget target;
  final String query;
  final ArtworkKind kind;
  final ArtworkSearchStatus status;
  final List<ArtworkCandidate> results;
  final int selectedIndex;
  final String? errorMessage;
  final bool usingSteamGridDb;

  bool get busy =>
      status == ArtworkSearchStatus.loading ||
      status == ArtworkSearchStatus.downloading;

  ArtworkCandidate? get selectedCandidate =>
      selectedIndex >= 0 && selectedIndex < results.length
      ? results[selectedIndex]
      : null;

  /// Moves focus in the cover grid (`dRow` / `dCol`).
  ArtworkSearchState moveGrid({int dRow = 0, int dCol = 0}) {
    if (results.isEmpty || busy) return this;
    final count = results.length;
    var next = selectedIndex;
    if (dCol != 0) {
      next = (selectedIndex + dCol).clamp(0, count - 1);
    } else if (dRow != 0) {
      final candidate = selectedIndex + dRow * gridColumns;
      if (candidate >= 0 && candidate < count) {
        next = candidate;
      } else if (dRow > 0 && selectedIndex < count - 1) {
        final currentRow = selectedIndex ~/ gridColumns;
        final lastRow = (count - 1) ~/ gridColumns;
        if (currentRow < lastRow) next = count - 1;
      }
    }
    return next == selectedIndex ? this : copyWith(selectedIndex: next);
  }

  ArtworkSearchState copyWith({
    String? query,
    ArtworkKind? kind,
    ArtworkSearchStatus? status,
    List<ArtworkCandidate>? results,
    int? selectedIndex,
    String? errorMessage,
    bool clearError = false,
    bool? usingSteamGridDb,
  }) => ArtworkSearchState(
    target: target,
    query: query ?? this.query,
    kind: kind ?? this.kind,
    status: status ?? this.status,
    results: results ?? this.results,
    selectedIndex: selectedIndex ?? this.selectedIndex,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    usingSteamGridDb: usingSteamGridDb ?? this.usingSteamGridDb,
  );

  @override
  bool operator ==(Object other) =>
      other is ArtworkSearchState &&
      other.target == target &&
      other.query == query &&
      other.kind == kind &&
      other.status == status &&
      listEquals(other.results, results) &&
      other.selectedIndex == selectedIndex &&
      other.errorMessage == errorMessage &&
      other.usingSteamGridDb == usingSteamGridDb;

  @override
  int get hashCode => Object.hash(
    target,
    query,
    kind,
    status,
    Object.hashAll(results),
    selectedIndex,
    errorMessage,
    usingSteamGridDb,
  );
}
