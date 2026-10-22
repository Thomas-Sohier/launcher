import 'package:flutter/foundation.dart';

/// What A picks in the browser: a folder to scan for games, or a picture for
/// the profile (Settings › Profile).
enum FolderPicker { gameFolder, avatar }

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
/// folder, row 0 is "Use this folder" and its subfolders follow — except in
/// [FolderPicker.avatar], where the pictures come first and there is no "Use
/// this folder" row: the picture itself is what A picks.
@immutable
class GameFolderBrowser extends GameFoldersPanel {
  GameFolderBrowser({
    required List<String> roots,
    this.path,
    required List<String> folders,
    List<String> images = const [],
    this.picker = FolderPicker.gameFolder,
    this.selected = 0,
    this.loading = false,
  }) : roots = List.unmodifiable(roots),
       folders = List.unmodifiable(folders),
       images = List.unmodifiable(images);

  final List<String> roots;
  final String? path;

  /// Subfolders of [path], or the roots when [path] is `null`.
  final List<String> folders;

  /// Pictures of [path], listed first in [FolderPicker.avatar]; empty in
  /// [FolderPicker.gameFolder], which never reads them.
  final List<String> images;
  final FolderPicker picker;
  @override
  final int selected;

  /// A listing is being read; the browser ignores A until it lands.
  final bool loading;

  bool get atRoots => path == null;

  /// The rows above the subfolders: the pictures, then the "Use this folder"
  /// row of the game-folder mode.
  int get _leading => images.length + (atRoots || picksPicture ? 0 : 1);

  bool get picksPicture => picker == FolderPicker.avatar;

  @override
  int rowCount(List<String> _) => _leading + folders.length;

  /// The picture A would pick, or null when the row is not one.
  String? get selectedImage =>
      picksPicture ? images.elementAtOrNull(selected) : null;

  /// The folder A would open; `null` on "Use this folder" and on a picture.
  String? get selectedFolder {
    if (selectedImage != null) return null;
    if (atRoots) return folders.elementAtOrNull(selected);
    final index = selected - _leading;
    return index < 0 ? null : folders.elementAtOrNull(index);
  }

  GameFolderBrowser copyWith({int? selected, bool? loading}) =>
      GameFolderBrowser(
        roots: roots,
        path: path,
        folders: folders,
        images: images,
        picker: picker,
        selected: selected ?? this.selected,
        loading: loading ?? this.loading,
      );

  @override
  bool operator ==(Object other) =>
      other is GameFolderBrowser &&
      path == other.path &&
      picker == other.picker &&
      selected == other.selected &&
      loading == other.loading &&
      listEquals(roots, other.roots) &&
      listEquals(folders, other.folders) &&
      listEquals(images, other.images);

  @override
  int get hashCode => Object.hash(
    path,
    picker,
    selected,
    loading,
    Object.hashAll(roots),
    Object.hashAll(folders),
    Object.hashAll(images),
  );
}
