import 'package:flutter/foundation.dart';

/// The game-folders panel of Settings while it is up: either the list of the
/// configured folders or the folder browser opened from it.
sealed class GameFoldersPanel {
  const GameFoldersPanel();

  int get selected;

  /// Number of rows the cursor moves over.
  int rowCount(List<String> folders);
}

/// Row 0 is "Add a folder…"; the configured folders follow, in their order.
@immutable
class GameFoldersList extends GameFoldersPanel {
  const GameFoldersList([this.selected = 0]);

  @override
  final int selected;

  @override
  int rowCount(List<String> folders) => folders.length + 1;

  /// The configured folder under the cursor; `null` on "Add a folder…".
  String? selectedFolder(List<String> folders) =>
      selected == 0 ? null : folders.elementAtOrNull(selected - 1);

  @override
  bool operator ==(Object other) =>
      other is GameFoldersList && selected == other.selected;

  @override
  int get hashCode => selected.hashCode;
}

/// Browses the file system, from the platform's [roots] down.
///
/// At the top ([path] is `null`) the rows are the roots themselves. Inside a
/// folder, row 0 is "Use this folder" and its subfolders follow.
@immutable
class GameFolderBrowser extends GameFoldersPanel {
  GameFolderBrowser({
    required List<String> roots,
    this.path,
    required List<String> folders,
    this.selected = 0,
    this.loading = false,
  }) : roots = List.unmodifiable(roots),
       folders = List.unmodifiable(folders);

  final List<String> roots;
  final String? path;

  /// Subfolders of [path], or the roots when [path] is `null`.
  final List<String> folders;
  @override
  final int selected;

  /// A listing is being read; the browser ignores A until it lands.
  final bool loading;

  bool get atRoots => path == null;

  @override
  int rowCount(List<String> _) => atRoots ? folders.length : folders.length + 1;

  /// The folder A would open; `null` on "Use this folder".
  String? get selectedFolder => atRoots
      ? folders.elementAtOrNull(selected)
      : selected == 0
      ? null
      : folders.elementAtOrNull(selected - 1);

  GameFolderBrowser copyWith({int? selected, bool? loading}) =>
      GameFolderBrowser(
        roots: roots,
        path: path,
        folders: folders,
        selected: selected ?? this.selected,
        loading: loading ?? this.loading,
      );

  @override
  bool operator ==(Object other) =>
      other is GameFolderBrowser &&
      path == other.path &&
      selected == other.selected &&
      loading == other.loading &&
      listEquals(roots, other.roots) &&
      listEquals(folders, other.folders);

  @override
  int get hashCode => Object.hash(
    path,
    selected,
    loading,
    Object.hashAll(roots),
    Object.hashAll(folders),
  );
}
