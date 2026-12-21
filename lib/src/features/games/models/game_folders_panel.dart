import 'package:flutter/foundation.dart';

/// What A picks in the browser: a folder to scan for games, a picture for the
/// profile (Settings › Profile), an application to add (Settings ›
/// Applications), or the new file or image of an added application (its
/// editor).
enum FolderPicker {
  gameFolder,
  avatar,
  application,
  applicationFile,
  applicationImage;

  /// Picks a file listed in the folder rather than the folder itself.
  bool get picksFile => this != gameFolder;

  /// Lists pictures rather than launchable files.
  bool get picksImage => this == avatar || this == applicationImage;

  /// Belongs to Settings › Applications.
  bool get isApplication =>
      this == application ||
      this == applicationFile ||
      this == applicationImage;
}

/// The rows of [ApplicationEditor], in order.
enum ApplicationField { file, image, profile, fullscreen, remove }

/// The panel of Settings while it is up: either the list of the configured
/// folders (or added applications) or the browser opened from it.
sealed class GameFoldersPanel {
  const GameFoldersPanel();

  int get selected;

  /// Number of rows the cursor moves over.
  int rowCount(List<String> folders);
}

/// Row 0 is "Add a folder…" (or "Add an application…" for [picker]
/// [FolderPicker.application]); the configured items follow, in their order.
@immutable
class GameFoldersList extends GameFoldersPanel {
  const GameFoldersList([
    this.selected = 0,
    this.picker = FolderPicker.gameFolder,
  ]);

  @override
  final int selected;
  final FolderPicker picker;

  @override
  int rowCount(List<String> folders) => folders.length + 1;

  /// The configured folder under the cursor; `null` on "Add a folder…".
  String? selectedFolder(List<String> folders) =>
      selected == 0 ? null : folders.elementAtOrNull(selected - 1);

  @override
  bool operator ==(Object other) =>
      other is GameFoldersList &&
      selected == other.selected &&
      picker == other.picker;

  @override
  int get hashCode => Object.hash(selected, picker);
}

/// Settings › Applications › an added application: what A changes on it.
@immutable
class ApplicationEditor extends GameFoldersPanel {
  const ApplicationEditor(this.id, [this.selected = 0]);

  final String id;
  @override
  final int selected;

  ApplicationField get field => ApplicationField.values[selected];

  @override
  int rowCount(List<String> _) => ApplicationField.values.length;

  @override
  bool operator ==(Object other) =>
      other is ApplicationEditor &&
      id == other.id &&
      selected == other.selected;

  @override
  int get hashCode => Object.hash(id, selected);
}

/// Browses the file system, from the platform's [roots] down.
///
/// At the top ([path] is `null`) the rows are the roots themselves. Inside a
/// folder, row 0 is "Use this folder" and its subfolders follow — except in
/// [FolderPicker.avatar], where the pictures come first and there is no "Use
/// this folder" row: the picture itself is what A picks. [FolderPicker.application]
/// works the same with the launchable files.
@immutable
class GameFolderBrowser extends GameFoldersPanel {
  GameFolderBrowser({
    required List<String> roots,
    this.path,
    required List<String> folders,
    List<String> files = const [],
    this.picker = FolderPicker.gameFolder,
    this.selected = 0,
    this.loading = false,
    this.showHidden = false,
  }) : roots = List.unmodifiable(roots),
       folders = List.unmodifiable(folders),
       files = List.unmodifiable(files);

  final List<String> roots;
  final String? path;

  /// Subfolders of [path], or the roots when [path] is `null`.
  final List<String> folders;

  /// Pictures or launchable files of [path], listed first when [picker]
  /// picks a file; empty in [FolderPicker.gameFolder], which never reads them.
  final List<String> files;
  final FolderPicker picker;
  @override
  final int selected;

  /// A listing is being read; the browser ignores A until it lands.
  final bool loading;

  /// Dot-folders are listed too (toggled with Y).
  final bool showHidden;

  bool get atRoots => path == null;

  /// The rows above the subfolders: the files, then the "Use this folder"
  /// row of the game-folder mode.
  int get _leading => files.length + (atRoots || picksFile ? 0 : 1);

  bool get picksFile => picker.picksFile;

  @override
  int rowCount(List<String> _) => _leading + folders.length;

  /// The file A would pick, or null when the row is not one.
  String? get selectedFile =>
      picksFile ? files.elementAtOrNull(selected) : null;

  /// The folder A would open; `null` on "Use this folder" and on a picture.
  String? get selectedFolder {
    if (selectedFile != null) return null;
    if (atRoots) return folders.elementAtOrNull(selected);
    final index = selected - _leading;
    return index < 0 ? null : folders.elementAtOrNull(index);
  }

  GameFolderBrowser copyWith({int? selected, bool? loading}) =>
      GameFolderBrowser(
        roots: roots,
        path: path,
        folders: folders,
        files: files,
        picker: picker,
        selected: selected ?? this.selected,
        loading: loading ?? this.loading,
        showHidden: showHidden,
      );

  @override
  bool operator ==(Object other) =>
      other is GameFolderBrowser &&
      path == other.path &&
      picker == other.picker &&
      selected == other.selected &&
      loading == other.loading &&
      showHidden == other.showHidden &&
      listEquals(roots, other.roots) &&
      listEquals(folders, other.folders) &&
      listEquals(files, other.files);

  @override
  int get hashCode => Object.hash(
    path,
    picker,
    selected,
    loading,
    showHidden,
    Object.hashAll(roots),
    Object.hashAll(folders),
    Object.hashAll(files),
  );
}
