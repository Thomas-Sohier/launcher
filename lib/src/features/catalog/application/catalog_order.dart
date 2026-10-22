// Pure ordering rules of the home rows, as on the console: the last launched
// first, and a long row cut short by an "All software" tile that opens the
// whole catalogue as a grid, in the order picked there (SoftwareSort).

import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';

/// Orders [nodes] by [recent] (catalogue ids, most recent first). A folder
/// ranks as its most recently launched child; nodes never launched follow,
/// in their own order. The sort is stable.
List<T> byRecency<T extends CatalogNode>(
  Iterable<T> nodes,
  List<String> recent,
) {
  if (recent.isEmpty) return List.unmodifiable(nodes);
  final rank = {for (final (index, id) in recent.indexed) id: index};
  int? rankOf(CatalogNode node) {
    if (node is! CatalogFolder) return rank[node.id];
    int? best;
    for (final child in node.children) {
      final childRank = rankOf(child);
      if (childRank != null && (best == null || childRank < best)) {
        best = childRank;
      }
    }
    return best;
  }

  final ranked = [
    for (final (index, node) in nodes.indexed)
      (index: index, rank: rankOf(node), node: node),
  ];
  ranked.sort((a, b) {
    final (ra, rb) = (a.rank, b.rank);
    if (ra != null && rb != null && ra != rb) return ra.compareTo(rb);
    if (ra != null && rb == null) return -1;
    if (ra == null && rb != null) return 1;
    return a.index.compareTo(b.index);
  });
  return List.unmodifiable([for (final entry in ranked) entry.node]);
}

/// [applications] in the [sort] order of the "All software" grid. Titles
/// compare without case or accents; a source groups its applications by
/// title, local entries first, then games, then each Moonlight host. Ties keep
/// the [byRecency] order.
List<CatalogApplication> bySoftwareSort(
  Iterable<CatalogApplication> applications,
  List<String> recent,
  SoftwareSort sort,
) {
  final ordered = byRecency(applications, recent);
  if (sort == SoftwareSort.recent) return ordered;
  int byTitle(CatalogApplication a, CatalogApplication b) =>
      _titleKey(a.title).compareTo(_titleKey(b.title));
  int bySource(CatalogApplication a, CatalogApplication b) {
    final kind = a.source.kind.index.compareTo(b.source.kind.index);
    if (kind != 0) return kind;
    final group = (a.source.groupId ?? '').compareTo(b.source.groupId ?? '');
    return group != 0 ? group : byTitle(a, b);
  }

  final compare = sort == SoftwareSort.title ? byTitle : bySource;
  // List.sort is not stable: the index keeps ties in recency order.
  final indexed = ordered.indexed.toList()
    ..sort((a, b) {
      final order = compare(a.$2, b.$2);
      return order != 0 ? order : a.$1.compareTo(b.$1);
    });
  return List.unmodifiable([
    for (final (_, application) in indexed) application,
  ]);
}

/// [title] lower-cased, with the accents of Latin letters dropped, so that
/// « Écran » sorts with the e.
String _titleKey(String title) {
  final key = StringBuffer();
  for (final char in title.toLowerCase().split('')) {
    final index = _accented.indexOf(char);
    key.write(index < 0 ? char : _unaccented[index]);
  }
  return key.toString();
}

const _accented = 'àáâãäåçèéêëìíîïñòóôõöøùúûüýÿ';
const _unaccented = 'aaaaaaceeeeiiiinoooooouuuuyy';

/// [row] cut to [limit] tiles (`home_row_limit`), followed by [all] when it
/// is longer.
List<CatalogNode> withAllSoftware(
  List<CatalogNode> row,
  AllSoftwareFolder all,
  int limit,
) => row.length <= limit ? row : List.unmodifiable([...row.take(limit), all]);

/// The "All software" tile: every application of the catalogue in one grid,
/// whatever its section or folder. Shown with its own glyph instead of the
/// folder preview, whose first artworks would repeat the row. [sort] is the
/// order of [children], shown in the footer while the grid is open.
class AllSoftwareFolder extends CatalogFolderNode {
  AllSoftwareFolder({
    required super.title,
    required super.children,
    this.sort = SoftwareSort.recent,
  }) : super(id: 'folder:all', badge: '${children.length}');

  final SoftwareSort sort;
}
