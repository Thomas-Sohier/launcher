import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/games/application/games_provider.dart';

/// The source a catalogue id comes from, by its namespace; null for one this
/// version does not know.
CatalogSourceKind? catalogSourceOf(String id) {
  final colon = id.indexOf(':');
  if (colon <= 0) return null;
  return switch (id.substring(0, colon)) {
    manualCatalogNamespace => CatalogSourceKind.manual,
    pcGamesNamespace => CatalogSourceKind.pcGame,
    final name => CatalogSourceKind.values.asNameMap()[name],
  };
}
