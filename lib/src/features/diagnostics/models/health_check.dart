// Models for system backend health checks and configuration backup results.
//
// No raw OS paths cross the diagnostic port boundary: health checks report
// translatable English keys and human-readable details, and backup results
// report the created folder name and file count.

import 'package:flutter/foundation.dart';

/// Outcome of a single backend health probe.
enum HealthStatus { ok, warning, unavailable, error }

/// One item in the system health report.
@immutable
class HealthCheckItem {
  const HealthCheckItem({
    required this.id,
    required this.labelKey,
    required this.status,
    this.detail,
  });

  /// Stable machine identifier (e.g. `inputplumber`, `storage`).
  final String id;

  /// Translatable English label key passed to `AppStrings.text`.
  final String labelKey;

  /// Severity / availability outcome.
  final HealthStatus status;

  /// Optional concise detail (translatable key or metric, never a raw OS path).
  final String? detail;

  @override
  bool operator ==(Object other) =>
      other is HealthCheckItem &&
      id == other.id &&
      labelKey == other.labelKey &&
      status == other.status &&
      detail == other.detail;

  @override
  int get hashCode => Object.hash(id, labelKey, status, detail);

  @override
  String toString() =>
      'HealthCheckItem($id: ${status.name}${detail == null ? '' : ' ($detail)'})';
}

/// Summary of an exported configuration and state backup.
@immutable
class BackupResult {
  const BackupResult({required this.directoryName, required this.fileCount});

  /// Name of the created backup directory (e.g. `backup-20261225-103000`).
  final String directoryName;

  /// Number of existing configuration/state files copied into the backup.
  final int fileCount;

  @override
  bool operator ==(Object other) =>
      other is BackupResult &&
      directoryName == other.directoryName &&
      fileCount == other.fileCount;

  @override
  int get hashCode => Object.hash(directoryName, fileCount);

  @override
  String toString() => 'BackupResult($directoryName, $fileCount files)';
}
