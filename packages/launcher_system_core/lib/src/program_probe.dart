// Cached, pure-filesystem PATH lookup for external executables. No process is
// ever spawned.

import 'dart:io';

import 'package:path/path.dart' as p;

/// Looks up executables along `PATH` (and optional extra directories) using
/// filesystem checks only, caching results until [clearCache] is called.
class ProgramProbe {
  ProgramProbe({
    Map<String, String>? environment,
    Future<bool> Function(String path)? exists,
    String? pathListSeparator,
  }) : _environment = environment ?? Platform.environment,
       _exists = exists ?? _defaultExists,
       _pathListSeparator =
           pathListSeparator ?? (Platform.isWindows ? ';' : ':');

  final Map<String, String> _environment;
  final Future<bool> Function(String path) _exists;
  final String _pathListSeparator;

  final Map<String, Future<String?>> _cache = {};

  static Future<bool> _defaultExists(String path) => File(path).exists();

  /// Full path of executable [name], searching [first] before `PATH`.
  /// Returns `null` when not found.
  Future<String?> find(String name, {List<String> first = const []}) {
    if (name.isEmpty) return Future.value();
    final key = first.isEmpty ? name : '$name\x00${first.join('\x00')}';
    final cached = _cache[key];
    if (cached != null) return cached;

    late final Future<String?> lookup;
    lookup = _lookup(name, first).catchError((Object error, StackTrace stack) {
      // Do not keep failed probes poisoned in the cache.
      if (identical(_cache[key], lookup)) {
        _cache.remove(key);
      }
      Error.throwWithStackTrace(error, stack);
    });
    _cache[key] = lookup;
    return lookup;
  }

  /// Whether executable [name] exists in [first] or `PATH`.
  Future<bool> has(String name, {List<String> first = const []}) async =>
      await find(name, first: first) != null;

  /// Clears all cached lookup results.
  void clearCache() => _cache.clear();

  Future<String?> _lookup(String name, List<String> first) async {
    final pathEnv = _environment['PATH'];
    final directories = <String>[
      ...first,
      if (pathEnv != null && pathEnv.isNotEmpty)
        ...pathEnv.split(_pathListSeparator).where((dir) => dir.isNotEmpty),
    ];
    for (final directory in directories) {
      final candidate = p.join(directory, name);
      if (await _exists(candidate)) return candidate;
    }
    return null;
  }
}
