// Async filesystem boundary for Linux sysfs / procfs trees.

import 'dart:io';

import 'package:path/path.dart' as p;

/// Asynchronous access to sysfs-style virtual files and directories.
abstract interface class SysfsFs {
  /// Reads [path] as text, or returns `null` when missing or unreadable.
  Future<String?> read(String path);

  /// Writes [value] to [path]. May throw [FileSystemException].
  Future<void> write(String path, String value);

  /// Whether [path] currently exists (file, directory, or valid symlink).
  Future<bool> exists(String path);

  /// Whether [path] can be opened for writing without mutating its contents.
  Future<bool> isWritable(String path);

  /// Sorted direct child paths under [path], or empty when missing/unreadable.
  Future<List<String>> listDirs(String path);
}

/// Real Linux sysfs implementation using non-blocking async `dart:io` calls.
class LinuxSysfsFs implements SysfsFs {
  const LinuxSysfsFs();

  @override
  Future<String?> read(String path) async {
    try {
      return await File(path).readAsString();
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<void> write(String path, String value) =>
      File(path).writeAsString(value);

  @override
  Future<bool> exists(String path) async {
    try {
      return await FileSystemEntity.type(path) != FileSystemEntityType.notFound;
    } on FileSystemException {
      return false;
    }
  }

  @override
  Future<bool> isWritable(String path) async {
    try {
      if (!await exists(path)) return false;
      final file = await File(path).open(mode: FileMode.writeOnlyAppend);
      await file.close();
      return true;
    } on FileSystemException {
      return false;
    }
  }

  @override
  Future<List<String>> listDirs(String path) async {
    try {
      final dir = Directory(path);
      if (!await dir.exists()) return const [];
      final entries = <String>[];
      await for (final entity in dir.list(followLinks: false)) {
        entries.add(entity.path);
      }
      entries.sort();
      return entries;
    } on FileSystemException {
      return const [];
    }
  }
}

/// In-memory [SysfsFs] implementation for deterministic unit tests.
class MemorySysfsFs implements SysfsFs {
  MemorySysfsFs({
    Map<String, String>? files,
    Set<String>? dirs,
    Set<String>? readOnlyPaths,
    bool Function(String path)? writablePredicate,
  }) : files = Map.of(files ?? const {}),
       dirs = Set.of(dirs ?? const {}),
       readOnlyPaths = Set.of(readOnlyPaths ?? const {}),
       _writablePredicate = writablePredicate;

  final Map<String, String> files;
  final Set<String> dirs;
  final Set<String> readOnlyPaths;
  final bool Function(String path)? _writablePredicate;

  String _norm(String path) => p.posix.normalize(path);

  @override
  Future<String?> read(String path) async => files[_norm(path)];

  @override
  Future<void> write(String path, String value) async {
    final normalized = _norm(path);
    if (!await isWritable(normalized)) {
      throw FileSystemException('Permission denied', normalized);
    }
    files[normalized] = value;
  }

  @override
  Future<bool> exists(String path) async {
    final normalized = _norm(path);
    if (files.containsKey(normalized) || dirs.contains(normalized)) {
      return true;
    }
    final prefix = normalized == '/' ? '/' : '$normalized/';
    return files.keys.any((k) => _norm(k).startsWith(prefix)) ||
        dirs.any((d) => _norm(d).startsWith(prefix));
  }

  @override
  Future<bool> isWritable(String path) async {
    final normalized = _norm(path);
    if (readOnlyPaths.contains(normalized)) return false;
    final predicate = _writablePredicate;
    if (predicate != null) return predicate(normalized);
    return true;
  }

  @override
  Future<List<String>> listDirs(String path) async {
    final parent = _norm(path);
    final children = <String>{};
    for (final filePath in files.keys) {
      final norm = _norm(filePath);
      final dir = p.posix.dirname(norm);
      if (dir == parent) {
        children.add(norm);
      } else if (_isAncestor(parent, norm)) {
        children.add(_directChild(parent, norm));
      }
    }
    for (final dirPath in dirs) {
      final norm = _norm(dirPath);
      if (norm != parent && _isAncestor(parent, norm)) {
        children.add(_directChild(parent, norm));
      }
    }
    final sorted = children.toList()..sort();
    return sorted;
  }

  bool _isAncestor(String parent, String candidate) {
    if (parent == '/') return candidate.startsWith('/') && candidate.length > 1;
    return candidate.startsWith('$parent/');
  }

  String _directChild(String parent, String candidate) {
    final relative = parent == '/'
        ? candidate.substring(1)
        : candidate.substring(parent.length + 1);
    final slash = relative.indexOf('/');
    final segment = slash < 0 ? relative : relative.substring(0, slash);
    return p.posix.join(parent, segment);
  }
}
