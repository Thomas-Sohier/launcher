// Contract for browsing files and folders on disk (used by Settings pickers:
// game folders, profile picture, manual applications, WireGuard configs).
// Kept separate from `GameLibraryPort` so non-game pickers do not depend on
// game scanning or launch specs.

/// A folder that could not be read, or browsing unavailable on this platform.
class FileBrowserException implements Exception {
  const FileBrowserException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract interface class FileBrowserPort {
  /// Where the folder browser starts: the home folder, mounted drives…
  Future<List<String>> roots();

  /// Starting points of the application picker: only the key places (the
  /// home folder and the file-system root on Linux).
  Future<List<String>> applicationRoots();

  /// Subfolders of [folder], sorted by name; dot-folders only with [hidden].
  Future<List<String>> subfolders(String folder, {bool hidden = false});

  /// Pictures directly inside [folder], sorted by name: the profile picture
  /// picker (Settings › Profile) browses the same places as the game folders,
  /// because a kiosk has no other file dialog.
  Future<List<String>> images(String folder);

  /// Files directly inside [folder] the launcher can start, sorted by name:
  /// the application picker (Settings › Applications). A `.exe` only counts
  /// when this platform runs them.
  Future<List<String>> applications(String folder);

  /// WireGuard configurations directly inside [folder], sorted by name: the
  /// file picker of Settings › Connections.
  Future<List<String>> wireGuardConfigs(String folder);
}

/// Fallback for platforms without file browsing.
class UnsupportedFileBrowser implements FileBrowserPort {
  const UnsupportedFileBrowser();

  static const _unsupported = FileBrowserException(
    'File browsing is not supported on this platform',
  );

  @override
  Future<List<String>> roots() async => throw _unsupported;

  @override
  Future<List<String>> applicationRoots() async => throw _unsupported;

  @override
  Future<List<String>> subfolders(String folder, {bool hidden = false}) async =>
      throw _unsupported;

  @override
  Future<List<String>> images(String folder) async => throw _unsupported;

  @override
  Future<List<String>> applications(String folder) async => throw _unsupported;

  @override
  Future<List<String>> wireGuardConfigs(String folder) async =>
      throw _unsupported;
}
