// What is told of an application under or beside its name: where it comes from
// and how long it was played.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/artwork_search/models/game_metadata.dart';
import 'package:switch_launcher/src/i18n/strings.dart';

/// Metadata shown beside the title:
/// - When fetched [metadata] is available: `Genre · Year · ★ Score` (falling
///   back to developer when genres are absent).
/// - Otherwise: the custom badge, else the source kind (omitting the noisy
///   `Local` label for manual entries), then the subtitle.
String applicationSource(
  CatalogApplication application,
  AppStrings strings, {
  GameMetadata? metadata,
}) {
  if (metadata != null) {
    final primary = metadata.genres.isNotEmpty
        ? metadata.genres.first
        : metadata.developers.isNotEmpty
        ? metadata.developers.first
        : null;
    final rich = [
      if (primary != null && primary.isNotEmpty) primary,
      if (metadata.releaseYear case final year?) '$year',
      if (metadata.metacriticScore case final score?) '★ $score',
    ];
    if (rich.isNotEmpty) return rich.join(' · ');
  }
  final badge = application.badge;
  final subtitle = application.subtitle;
  return [
    if (badge != null && badge.isNotEmpty)
      badge
    else if (application.source.kind != CatalogSourceKind.manual)
      strings.text(application.source.kind.label),
    if (subtitle != null && subtitle.isNotEmpty) subtitle,
  ].join(' · ');
}

/// [source] then the time [played], in fixed-width figures.
List<InlineSpan> applicationMetaSpans(
  HomeStyle home, {
  required String source,
  String? played,
}) => [
  if (source.isNotEmpty) TextSpan(text: source, style: home.selectedSubtitle),
  if (played != null) ...[
    if (source.isNotEmpty) ...[
      WidgetSpan(child: SizedBox(width: home.metaDotGap)),
      TextSpan(text: ' · ', style: home.metaSeparator),
      WidgetSpan(child: SizedBox(width: home.metaDotGap)),
    ],
    TextSpan(text: played, style: home.metaFigures),
  ],
];
