import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';

/// Pure presentation service which turns source applications into a tree.
class CatalogOrganizer {
  const CatalogOrganizer(this.folderSources);

  final Set<String> folderSources;

  List<CatalogNode> organize(Iterable<CatalogApplication> applications) {
    final local = <CatalogApplication>[];
    final moonlightByHost = <String, List<CatalogApplication>>{};
    final other = <CatalogApplication>[];

    for (final app in applications) {
      switch (app.source.kind) {
        case CatalogSourceKind.local:
          local.add(app);
        case CatalogSourceKind.moonlight:
          final host = app.source.groupId ?? 'default';
          moonlightByHost.putIfAbsent(host, () => []).add(app);
        case CatalogSourceKind.other:
          other.add(app);
      }
    }

    final result = <CatalogNode>[];
    if (local.isNotEmpty) {
      if (folderSources.contains('local')) {
        result.add(
          CatalogFolderNode(
            id: 'folder:local',
            title: 'PC local',
            badge: '${local.length}',
            children: local,
          ),
        );
      } else {
        result.addAll(local);
      }
    }
    for (final entry in moonlightByHost.entries) {
      if (folderSources.contains('moonlight')) {
        result.add(
          CatalogFolderNode(
            id: 'folder:moonlight:${entry.key}',
            title: 'Moonlight',
            subtitle: entry.value.first.subtitle,
            badge: '${entry.value.length}',
            children: entry.value,
          ),
        );
      } else {
        result.addAll(entry.value);
      }
    }
    result.addAll(other);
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
