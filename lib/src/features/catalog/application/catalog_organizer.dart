import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';

/// Pure presentation service which turns source applications into a tree.
class CatalogOrganizer {
  const CatalogOrganizer(this.folderSources);

  final Set<String> folderSources;

  /// Sources that can become a folder, in display order, with the folder's
  /// title. A kind outside this list (`other`) is never grouped.
  static const folderTitles = {
    CatalogSourceKind.local: 'PC local',
    CatalogSourceKind.steam: 'Steam',
    CatalogSourceKind.flatpak: 'Flatpak',
    CatalogSourceKind.desktop: 'Applications',
    CatalogSourceKind.emulation: 'Emulation',
  };

  /// Whether [folderSources] groups at least one known source.
  static bool groupsAny(Set<String> folderSources) =>
      folderTitles.keys.any((kind) => folderSources.contains(kind.name));

  List<CatalogNode> organize(Iterable<CatalogApplication> applications) {
    final byKind = <CatalogSourceKind, List<CatalogApplication>>{};
    for (final app in applications) {
      byKind.putIfAbsent(app.source.kind, () => []).add(app);
    }

    final result = <CatalogNode>[];
    for (final MapEntry(key: kind, value: title) in folderTitles.entries) {
      final group = byKind[kind];
      if (group == null || group.isEmpty) continue;
      if (folderSources.contains(kind.name)) {
        result.add(
          CatalogFolderNode(
            id: 'folder:${kind.name}',
            title: title,
            badge: '${group.length}',
            children: group,
          ),
        );
      } else {
        result.addAll(group);
      }
    }
    result.addAll(byKind[CatalogSourceKind.other] ?? const []);
    return List.unmodifiable(result);
  }
}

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
