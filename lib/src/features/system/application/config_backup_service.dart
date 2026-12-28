// Structured JSON backup and restore for allow-listed launcher configuration
// and state files. Writes are atomic and all inputs are validated before any
// file is touched.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/shared/io/atomic_file.dart';

/// Failure during config backup export or import validation.
class ConfigBackupException implements Exception {
  const ConfigBackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Result summary of a backup export or import operation.
@immutable
class ConfigBackupSummary {
  const ConfigBackupSummary({
    required this.fileCount,
    required this.exportedAt,
  });

  final int fileCount;
  final DateTime exportedAt;

  @override
  bool operator ==(Object other) =>
      other is ConfigBackupSummary &&
      other.fileCount == fileCount &&
      other.exportedAt == exportedAt;

  @override
  int get hashCode => Object.hash(fileCount, exportedAt);

  @override
  String toString() =>
      'ConfigBackupSummary(fileCount=$fileCount, exportedAt=$exportedAt)';
}

/// Exports and restores only the fixed allowlist of launcher config/state
/// files in a versioned JSON envelope.
class ConfigBackupService {
  ConfigBackupService({
    required String configDir,
    required String stateDir,
    DateTime Function()? clock,
  }) : _configDir = configDir,
       _stateDir = stateDir,
       _clock = clock ?? DateTime.now;

  static const int schemaVersion = 1;

  /// Hard cap on imported/exported backup JSON payloads (10 MiB).
  static const int maxBackupBytes = 10 * 1024 * 1024;

  static const String configFileName = 'config.toml';

  static const List<String> stateFileNames = [
    'perf_profiles.json',
    'controller_profiles.json',
    'launch_history.json',
    'play_time.json',
    'energy_log.json',
    'audio_route_volumes.json',
    'quick_levels.json',
    'pad_sensors.json',
  ];

  static const Set<String> _allowedConfigFiles = {configFileName};
  static final Set<String> _allowedStateFiles = Set<String>.unmodifiable(
    stateFileNames,
  );
  static const Set<String> _allowedTopLevelKeys = {
    'schemaVersion',
    'exportedAt',
    'config',
    'state',
  };

  final String _configDir;
  final String _stateDir;
  final DateTime Function() _clock;

  /// Encodes all existing allow-listed config and state files as JSON.
  Future<String> exportToJson() async {
    final snapshot = await _buildExport();
    return jsonEncode(snapshot.payload);
  }

  /// Atomically writes a backup archive JSON to [targetPath].
  Future<ConfigBackupSummary> exportToFile(String targetPath) async {
    final snapshot = await _buildExport();
    final encoded = jsonEncode(snapshot.payload);
    final size = utf8.encode(encoded).length;
    if (size > maxBackupBytes) {
      throw const ConfigBackupException('Backup exceeds maximum allowed size');
    }
    try {
      await atomicWriteString(targetPath, encoded);
    } on FileSystemException catch (e) {
      throw ConfigBackupException(e.osError?.message ?? e.message);
    }
    return ConfigBackupSummary(
      fileCount: snapshot.fileCount,
      exportedAt: snapshot.exportedAt,
    );
  }

  /// Validates [rawJson] completely before writing any file atomically.
  Future<ConfigBackupSummary> importFromJson(String rawJson) async {
    final bytes = utf8.encode(rawJson);
    if (bytes.length > maxBackupBytes) {
      throw const ConfigBackupException('Backup exceeds maximum allowed size');
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } on FormatException catch (e) {
      throw ConfigBackupException('Invalid JSON backup: ${e.message}');
    }

    if (decoded is! Map<String, Object?>) {
      throw const ConfigBackupException('Backup root must be a JSON object');
    }

    for (final key in decoded.keys) {
      if (!_allowedTopLevelKeys.contains(key)) {
        throw ConfigBackupException('Unknown backup field: $key');
      }
    }

    final version = decoded['schemaVersion'];
    if (version is! int || version != schemaVersion) {
      throw ConfigBackupException('Unsupported backup schemaVersion: $version');
    }

    final exportedAt = _parseExportedAt(decoded['exportedAt']);
    final configEntries = _validateSection(
      decoded['config'],
      sectionName: 'config',
      allowlist: _allowedConfigFiles,
    );
    final stateEntries = _validateSection(
      decoded['state'],
      sectionName: 'state',
      allowlist: _allowedStateFiles,
    );

    try {
      for (final entry in configEntries.entries) {
        await atomicWriteString(p.join(_configDir, entry.key), entry.value);
      }
      for (final entry in stateEntries.entries) {
        await atomicWriteString(p.join(_stateDir, entry.key), entry.value);
      }
    } on FileSystemException catch (e) {
      throw ConfigBackupException(e.osError?.message ?? e.message);
    }

    return ConfigBackupSummary(
      fileCount: configEntries.length + stateEntries.length,
      exportedAt: exportedAt,
    );
  }

  /// Reads [sourcePath] (enforcing [maxBackupBytes]) and delegates to
  /// [importFromJson].
  Future<ConfigBackupSummary> importFromFile(String sourcePath) async {
    final file = File(sourcePath);
    try {
      if (!await file.exists()) {
        throw const ConfigBackupException('Backup file does not exist');
      }
      final length = await file.length();
      if (length > maxBackupBytes) {
        throw const ConfigBackupException(
          'Backup exceeds maximum allowed size',
        );
      }
      final raw = await file.readAsString();
      return await importFromJson(raw);
    } on ConfigBackupException {
      rethrow;
    } on FileSystemException catch (e) {
      throw ConfigBackupException(e.osError?.message ?? e.message);
    }
  }

  Future<({Map<String, Object?> payload, int fileCount, DateTime exportedAt})>
  _buildExport() async {
    final exportedAt = _clock().toUtc();
    final configFiles = <String, String>{};
    final stateFiles = <String, String>{};

    final configContent = await _readIfExists(
      p.join(_configDir, configFileName),
    );
    if (configContent != null) {
      configFiles[configFileName] = configContent;
    }

    for (final fileName in stateFileNames) {
      final content = await _readIfExists(p.join(_stateDir, fileName));
      if (content != null) {
        stateFiles[fileName] = content;
      }
    }

    final payload = <String, Object?>{
      'schemaVersion': schemaVersion,
      'exportedAt': exportedAt.toIso8601String(),
      'config': configFiles,
      'state': stateFiles,
    };

    return (
      payload: payload,
      fileCount: configFiles.length + stateFiles.length,
      exportedAt: exportedAt,
    );
  }

  Future<String?> _readIfExists(String path) async {
    final file = File(path);
    try {
      if (!await file.exists()) return null;
      return await file.readAsString();
    } on FileSystemException catch (e) {
      throw ConfigBackupException(e.osError?.message ?? e.message);
    }
  }

  DateTime _parseExportedAt(Object? raw) {
    if (raw == null) return _clock().toUtc();
    if (raw is! String) {
      throw const ConfigBackupException(
        'exportedAt must be an ISO-8601 string',
      );
    }
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) {
      throw const ConfigBackupException('exportedAt is not a valid timestamp');
    }
    return parsed.toUtc();
  }

  Map<String, String> _validateSection(
    Object? raw, {
    required String sectionName,
    required Set<String> allowlist,
  }) {
    if (raw == null) return const {};
    if (raw is! Map<String, Object?>) {
      throw ConfigBackupException('$sectionName section must be a JSON object');
    }
    final validated = <String, String>{};
    for (final entry in raw.entries) {
      final fileName = entry.key;
      if (_hasPathTraversal(fileName)) {
        throw ConfigBackupException('Invalid file path in backup: $fileName');
      }
      if (!allowlist.contains(fileName)) {
        throw ConfigBackupException(
          'Unexpected file in $sectionName section: $fileName',
        );
      }
      final value = entry.value;
      if (value is! String) {
        throw ConfigBackupException('File content for $fileName must be text');
      }
      validated[fileName] = value;
    }
    return validated;
  }

  static bool _hasPathTraversal(String name) =>
      name.isEmpty ||
      name.contains('/') ||
      name.contains(r'\') ||
      name.contains('..') ||
      name != p.posix.basename(name);
}
