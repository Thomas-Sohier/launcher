// Pure ordering rules of the home rows, as on the console: the last launched
// first, and a long row cut short by an "All software" tile that opens the
// whole catalogue as a grid.

import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';

/// Tiles a home row shows before the "All software" tile takes over.
const homeRowLimit = 12;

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

/// [row] cut to [homeRowLimit] tiles, followed by [all] when it is longer.
List<CatalogNode> withAllSoftware(
  List<CatalogNode> row,
  AllSoftwareFolder all,
) => row.length <= homeRowLimit
    ? row
    : List.unmodifiable([...row.take(homeRowLimit), all]);

/// The "All software" tile: every application of the catalogue in one grid,
/// whatever its section or folder. Shown with its own glyph instead of the
/// folder preview, whose first artworks would repeat the row.
class AllSoftwareFolder extends CatalogFolderNode {
  AllSoftwareFolder({required super.title, required super.children})
    : super(id: 'folder:all', badge: '${children.length}');
}
