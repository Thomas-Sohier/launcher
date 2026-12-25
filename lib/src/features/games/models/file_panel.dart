import 'package:flutter/foundation.dart';

/// What A picks in the browser: a folder to scan for games, a picture for the
/// profile (Settings › Profile), an application to add (Settings ›
/// Applications), the new file, image or working folder of an added
/// application (its sub-page), or a WireGuard configuration (Settings ›
/// Connections).
enum FolderPicker {
  gameFolder,
  avatar,
  application,
  applicationFile,
  applicationImage,
  applicationFolder,
  wireGuardConfig;

  /// Picks a file listed in the folder rather than the folder itself.
  bool get picksFile => this != gameFolder && this != applicationFolder;

  /// Lists pictures rather than launchable files.
  bool get picksImage => this == avatar || this == applicationImage;
}

/// The panel of Settings while it is up: browses the file system, from the
/// platform's [roots] down.
///
/// At the top ([path] is `null`) the rows are the roots themselves. Inside a
/// folder, row 0 is "Use this folder" and its subfolders follow — except when
/// [picker] picks a file, where the files come first and there is no "Use
/// this folder" row: the file itself is what A picks.
@immutable
class FilePanel {
  FilePanel({
    required List<String> roots,
    this.path,
    required List<String> folders,
    List<String> files = const [],
    this.picker = FolderPicker.gameFolder,
    this.target,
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
  /// picks a file; empty when it picks a folder, which never reads them.
  final List<String> files;
  final FolderPicker picker;

  /// Id of the application the pick is for.
  final String? target;
  final int selected;

  /// A listing is being read; the browser ignores A until it lands.
  final bool loading;

  /// Dot-folders are listed too (toggled with Y).
  final bool showHidden;

  bool get atRoots => path == null;

  /// The rows above the subfolders: the files, then the "Use this folder"
  /// row of the folder modes.
  int get _leading => files.length + (atRoots || picksFile ? 0 : 1);

  bool get picksFile => picker.picksFile;

  int get rowCount => _leading + folders.length;

  /// The file A would pick, or null when the row is not one.
  String? get selectedFile =>
      picksFile ? files.elementAtOrNull(selected) : null;

  /// The folder A would open; `null` on "Use this folder" and on a file.
  String? get selectedFolder {
    if (selectedFile != null) return null;
    if (atRoots) return folders.elementAtOrNull(selected);
    final index = selected - _leading;
    return index < 0 ? null : folders.elementAtOrNull(index);
  }

  FilePanel copyWith({int? selected, bool? loading}) => FilePanel(
    roots: roots,
    path: path,
    folders: folders,
    files: files,
    picker: picker,
    target: target,
    selected: selected ?? this.selected,
    loading: loading ?? this.loading,
    showHidden: showHidden,
  );

  @override
  bool operator ==(Object other) =>
      other is FilePanel &&
      path == other.path &&
      picker == other.picker &&
      target == other.target &&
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
    target,
    selected,
    loading,
    showHidden,
    Object.hashAll(roots),
    Object.hashAll(folders),
    Object.hashAll(files),
  );
}
