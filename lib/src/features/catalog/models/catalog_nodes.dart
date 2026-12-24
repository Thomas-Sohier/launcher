import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';

/// `CatalogSource.groupId` (and id namespace) of the games found in the game
/// folders: local entries that are not user additions.
const gamesGroupId = 'games';

abstract interface class CatalogFolder implements CatalogNode {
  List<CatalogNode> get children;
}

@immutable
class CatalogApplicationSection implements CatalogSection {
  CatalogApplicationSection({
    required this.name,
    required List<CatalogApplication> entries,
  }) : entries = List.unmodifiable(entries);
  @override
  final String name;
  @override
  final List<CatalogApplication> entries;

  @override
  bool operator ==(Object other) =>
      other is CatalogApplicationSection &&
      name == other.name &&
      listEquals(entries, other.entries);

  @override
  int get hashCode => Object.hash(name, Object.hashAll(entries));
}

@immutable
class CatalogNodeSection implements CatalogSection {
  CatalogNodeSection({required this.name, required List<CatalogNode> entries})
    : entries = List.unmodifiable(entries);
  @override
  final String name;
  @override
  final List<CatalogNode> entries;

  @override
  bool operator ==(Object other) =>
      other is CatalogNodeSection &&
      name == other.name &&
      listEquals(entries, other.entries);

  @override
  int get hashCode => Object.hash(name, Object.hashAll(entries));
}

/// Compatibilité pour les vues qui manipulent une section hétérogène. Le
/// contrôle de type rend l'opération explicitement invalide pour un dossier.
extension CatalogNodeLaunch on CatalogNode {
  ApplicationLaunchSpec get launchSpec {
    if (this case final CatalogApplication application) {
      return application.launchSpec;
    }
    throw StateError('Catalog folders do not have a launch spec');
  }
}

/// Adapts a source-specific application while enforcing a stable namespace.
@immutable
class CatalogApplicationAdapter implements CatalogApplication {
  const CatalogApplicationAdapter({
    required this.namespace,
    required this.sourceId,
    required this.title,
    required this.launchSpec,
    this.source = const CatalogSource(kind: CatalogSourceKind.other),
    this.subtitle,
    this.badge,
    this.artwork,
  });

  final String namespace;
  final String sourceId;
  @override
  String get id => '$namespace:$sourceId';
  @override
  final String title;
  @override
  final String? subtitle;
  @override
  final CatalogSource source;
  @override
  final String? badge;
  @override
  final Uri? artwork;
  @override
  final ApplicationLaunchSpec launchSpec;

  @override
  bool operator ==(Object other) =>
      other is CatalogApplicationAdapter &&
      namespace == other.namespace &&
      sourceId == other.sourceId &&
      title == other.title &&
      subtitle == other.subtitle &&
      badge == other.badge &&
      artwork == other.artwork &&
      source == other.source &&
      launchSpec == other.launchSpec;

  @override
  int get hashCode => Object.hash(
    namespace,
    sourceId,
    title,
    subtitle,
    badge,
    artwork,
    source,
    launchSpec,
  );
}
