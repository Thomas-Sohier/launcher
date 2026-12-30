/// Content-addressed pass cache for `tool/check.dart` steps.
///
/// Stores one JSON file per step under `.dart_tool/check_cache/` (gitignored)
/// recording the SHA-256 input digest of the last successful run.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// Directories skipped when hashing input trees.
const Set<String> _ignoredDirs = <String>{'.dart_tool', 'build', '.git'};

/// Content-addressed pass cache stored in [cacheDir].
final class StepCache {
  const StepCache(this.cacheDir);

  /// Directory where per-step JSON cache entries are stored.
  final String cacheDir;

  /// Computes a deterministic SHA-256 digest over all files under [paths]
  /// (resolved relative to [root]) plus any [extra] key-value salt entries.
  ///
  /// Directories named `.dart_tool`, `build`, or `.git` are skipped.
  String computeHash({
    required List<String> paths,
    required String root,
    Map<String, String> extra = const <String, String>{},
  }) {
    final filesByRelPath = <String, File>{};

    for (final rawPath in paths) {
      final fullPath = p.isAbsolute(rawPath) ? rawPath : p.join(root, rawPath);
      final entityType = FileSystemEntity.typeSync(
        fullPath,
        followLinks: false,
      );
      if (entityType == FileSystemEntityType.file) {
        final rel = _relativePosix(fullPath, root);
        filesByRelPath[rel] = File(fullPath);
      } else if (entityType == FileSystemEntityType.directory) {
        _collectDirectory(Directory(fullPath), root, filesByRelPath);
      }
    }

    final sortedRelPaths = filesByRelPath.keys.toList()..sort();
    final sortedExtraKeys = extra.keys.toList()..sort();

    final digestSink = _DigestSink();
    final inputSink = sha256.startChunkedConversion(digestSink);
    try {
      for (final relPath in sortedRelPaths) {
        final bytes = filesByRelPath[relPath]!.readAsBytesSync();
        inputSink
          ..add(utf8.encode('F:${relPath.length}:$relPath:${bytes.length}\n'))
          ..add(bytes)
          ..add(const <int>[0x0a]);
      }

      for (final key in sortedExtraKeys) {
        final value = extra[key]!;
        inputSink.add(
          utf8.encode('E:${key.length}:$key=${value.length}:$value\n'),
        );
      }
    } finally {
      inputSink.close();
    }

    return digestSink.value.toString();
  }

  /// Returns `true` iff a valid cache record exists for [stepKey] with matching
  /// [hash]. Missing or corrupt cache files return `false` without throwing.
  bool isHit(String stepKey, String hash) {
    final file = File(_entryPath(stepKey));
    if (!file.existsSync()) return false;
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map<String, Object?>) {
        return decoded['hash'] == hash;
      }
      return false;
    } on Object {
      return false;
    }
  }

  /// Atomically records a passing [hash] for [stepKey].
  void recordPass(String stepKey, String hash) {
    final dir = Directory(cacheDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }

    final targetPath = _entryPath(stepKey);
    final sanitized = _sanitizeKey(stepKey);
    final tempPath = p.join(
      cacheDir,
      '.$sanitized.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    final payload = jsonEncode(<String, Object?>{
      'hash': hash,
      'recordedAt': DateTime.now().toUtc().toIso8601String(),
    });

    final tempFile = File(tempPath);
    tempFile.writeAsStringSync(payload, flush: true);
    tempFile.renameSync(targetPath);
  }

  /// Removes [cacheDir] and all stored cache entries if it exists.
  void clear() {
    final dir = Directory(cacheDir);
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  }

  String _entryPath(String stepKey) =>
      p.join(cacheDir, '${_sanitizeKey(stepKey)}.json');

  static void _collectDirectory(
    Directory dir,
    String root,
    Map<String, File> out,
  ) {
    for (final entity in dir.listSync(followLinks: false)) {
      final name = p.basename(entity.path);
      if (entity is Directory) {
        if (_ignoredDirs.contains(name)) continue;
        _collectDirectory(entity, root, out);
      } else if (entity is File) {
        out[_relativePosix(entity.path, root)] = entity;
      }
    }
  }

  static String _relativePosix(String fullPath, String root) {
    final rel = p.relative(fullPath, from: root).replaceAll('\\', '/');
    return p.posix.normalize(rel);
  }

  static String _sanitizeKey(String stepKey) {
    final cleaned = stepKey.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final prefix = cleaned.isEmpty ? 'step' : cleaned;
    final suffix = sha256
        .convert(utf8.encode(stepKey))
        .toString()
        .substring(0, 8);
    return '${prefix}_$suffix';
  }
}

final class _DigestSink implements Sink<Digest> {
  Digest? _value;

  Digest get value => _value!;

  @override
  void add(Digest data) {
    _value = data;
  }

  @override
  void close() {}
}
