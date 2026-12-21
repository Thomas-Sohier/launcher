import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/models/library_filter.dart';

/// Pure presentation service which turns source applications into a tree.
class CatalogOrganizer {
  const CatalogOrganizer(this.folderSources, this.titleOf);

  final Set<String> folderSources;

  /// Translated title of a folder category.
  final String Function(LibraryFilter category) titleOf;

  /// Names of [LibraryFilter.folders] before `local` was split into PC games
  /// and user additions and Flatpak and desktop entries merged.
  static const _legacy = {
    'local': [LibraryFilter.pcGames, LibraryFilter.mine],
    'flatpak': [LibraryFilter.applications],
    'desktop': [LibraryFilter.applications],
  };

  /// Whether [name] in `folder_sources` is understood.
  static bool isKnown(String name) =>
      _legacy.containsKey(name) ||
      LibraryFilter.folders.any((category) => category.name == name);

  /// The categories [folderSources] groups, in folder order.
  static List<LibraryFilter> grouped(Set<String> folderSources) => [
    for (final category in LibraryFilter.folders)
      if (folderSources.contains(category.name) ||
          folderSources.any(
            (name) => _legacy[name]?.contains(category) ?? false,
          ))
        category,
  ];

  List<CatalogNode> organize(Iterable<CatalogApplication> applications) {
    final folders = grouped(folderSources);
    final byCategory = <LibraryFilter, List<CatalogApplication>>{};
    final loose = <CatalogApplication>[];
    for (final app in applications) {
      final category = LibraryFilter.categoryOf(app);
      if (category != null && folders.contains(category)) {
        byCategory.putIfAbsent(category, () => []).add(app);
      } else {
        loose.add(app);
      }
    }
    return List.unmodifiable([
      for (final category in folders)
        if (byCategory[category] case final group?)
          CatalogFolderNode(
            id: 'folder:${category.name}',
            title: titleOf(category),
            badge: '${group.length}',
            children: group,
          ),
      ...loose,
    ]);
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
