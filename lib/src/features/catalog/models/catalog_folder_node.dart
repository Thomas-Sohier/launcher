import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';

@immutable
class CatalogFolderNode implements CatalogFolder {
  CatalogFolderNode({
    required this.id,
    required this.title,
    required List<CatalogNode> children,
    this.subtitle,
    this.badge,
    this.artwork,
  }) : children = List.unmodifiable(children);

  @override
  final String id;
  @override
  final String title;
  @override
  final String? subtitle;
  @override
  final String? badge;
  @override
  final Uri? artwork;
  @override
  final List<CatalogNode> children;

  @override
  bool operator ==(Object other) =>
      other is CatalogFolderNode &&
      id == other.id &&
      title == other.title &&
      subtitle == other.subtitle &&
      badge == other.badge &&
      artwork == other.artwork &&
      listEquals(children, other.children);

  @override
  int get hashCode => Object.hash(
    id,
    title,
    subtitle,
    badge,
    artwork,
    Object.hashAll(children),
  );
}

/// The "All software" tile: every application of the catalogue in one grid,
/// whatever its section or folder.
class AllSoftwareFolder extends CatalogFolderNode {
  AllSoftwareFolder({
    required super.title,
    required super.children,
    this.shown = const {},
  }) : super(id: 'folder:all', badge: '${children.length}');

  /// Ids of the tiles beside this one: its preview shows other ones first.
  final Set<String> shown;

  @override
  bool operator ==(Object other) =>
      other is AllSoftwareFolder &&
      setEquals(shown, other.shown) &&
      super == other;

  @override
  int get hashCode =>
      Object.hash(super.hashCode, Object.hashAllUnordered(shown));
}
