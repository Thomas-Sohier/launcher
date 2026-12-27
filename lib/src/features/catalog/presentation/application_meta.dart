// What is told of an application under or beside its name: where it comes from
// and how long it was played.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/i18n/strings.dart';

/// "Flatpak · Streaming PC": the badge of [application], else the kind of its
/// source, then its subtitle.
String applicationSource(CatalogApplication application, AppStrings strings) {
  final badge = application.badge;
  final subtitle = application.subtitle;
  return [
    if (badge != null && badge.isNotEmpty)
      badge
    else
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
