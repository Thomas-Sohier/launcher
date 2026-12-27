// Models for system backend health checks and configuration backup results.
//
// No raw OS paths and no interface text cross the diagnostic port boundary:
// health checks report typed services, states and figures that the interface
// words, and backup results report the created folder name and file count.

import 'package:flutter/foundation.dart';

/// Outcome of a single backend health probe.
enum HealthStatus { ok, warning, unavailable, error }

/// A backend the system health probes.
enum HealthService {
  inputPlumber,
  compositor,
  networkManager,
  uPower,
  umuRun,
  mako,
  memoryCgroup,
  storage,
}

/// What a probed backend answered, beyond its [HealthStatus].
enum HealthState {
  active,
  inactive,
  available,
  unavailable,
  detected,
  notDetected,
  notInstalled,
  enabled,
  disabled,
}

/// The detail of a health check, for the interface to word.
@immutable
sealed class HealthDetail {
  const HealthDetail();
}

/// A state of the service.
final class HealthStateDetail extends HealthDetail {
  const HealthStateDetail(this.state);

  final HealthState state;

  @override
  bool operator ==(Object other) =>
      other is HealthStateDetail && state == other.state;

  @override
  int get hashCode => Object.hash(HealthStateDetail, state);

  @override
  String toString() => state.name;
}

/// A technical name shown as is in every language (e.g. `gamescope`).
final class HealthNameDetail extends HealthDetail {
  const HealthNameDetail(this.name);

  final String name;

  @override
  bool operator ==(Object other) =>
      other is HealthNameDetail && name == other.name;

  @override
  int get hashCode => Object.hash(HealthNameDetail, name);

  @override
  String toString() => name;
}

/// Free space left on a disk.
final class HealthFreeSpace extends HealthDetail {
  const HealthFreeSpace({required this.freeBytes, required this.freePercent});

  final int freeBytes;

  /// Share of the disk that is free, from 0 to 100.
  final int freePercent;

  @override
  bool operator ==(Object other) =>
      other is HealthFreeSpace &&
      freeBytes == other.freeBytes &&
      freePercent == other.freePercent;

  @override
  int get hashCode => Object.hash(freeBytes, freePercent);

  @override
  String toString() => '$freeBytes B free ($freePercent%)';
}

/// One item in the system health report.
@immutable
class HealthCheckItem {
  const HealthCheckItem({
    required this.service,
    required this.status,
    this.detail,
  });

  /// The backend that was probed.
  final HealthService service;

  /// Severity / availability outcome.
  final HealthStatus status;

  /// Optional concise detail (never a raw OS path).
  final HealthDetail? detail;

  @override
  bool operator ==(Object other) =>
      other is HealthCheckItem &&
      service == other.service &&
      status == other.status &&
      detail == other.detail;

  @override
  int get hashCode => Object.hash(service, status, detail);

  @override
  String toString() =>
      'HealthCheckItem(${service.name}: ${status.name}'
      '${detail == null ? '' : ' ($detail)'})';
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
