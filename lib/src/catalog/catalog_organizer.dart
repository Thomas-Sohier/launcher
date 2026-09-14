import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/catalog/catalog_application.dart';

/// Pure presentation service which turns source applications into a tree.
class CatalogOrganizer {
  const CatalogOrganizer(this.folderSources);

  final Set<String> folderSources;

  List<CatalogNode> organize(Iterable<CatalogApplication> applications) {
    final local = <CatalogApplication>[];
    final moonlightByHost = <String, List<CatalogApplication>>{};
    final other = <CatalogApplication>[];

    for (final app in applications) {
      if (app.id.startsWith('local:')) {
        local.add(app);
      } else if (app.id.startsWith('moonlight:')) {
        final remainder = app.id.substring('moonlight:'.length);
        final separator = remainder.indexOf(':');
        final host =
            separator < 0 ? remainder : remainder.substring(0, separator);
        moonlightByHost.putIfAbsent(host, () => []).add(app);
      } else {
        other.add(app);
      }
    }

    final result = <CatalogNode>[];
    if (local.isNotEmpty) {
      if (folderSources.contains('local')) {
        result.add(CatalogFolderNode(
          id: 'folder:local',
          title: 'PC local',
          badge: '${local.length}',
          children: local,
        ));
      } else {
        result.addAll(local);
      }
    }
    for (final entry in moonlightByHost.entries) {
      if (folderSources.contains('moonlight')) {
        result.add(CatalogFolderNode(
          id: 'folder:moonlight:${entry.key}',
          title: 'Moonlight',
          subtitle: entry.value.first.subtitle,
          badge: '${entry.value.length}',
          children: entry.value,
        ));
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
}
