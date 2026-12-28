// Contract for listing mounted storage volumes and safely ejecting removable
// media.
//
// Platform selection happens once in `providers/system_providers.dart`.

import 'package:meta/meta.dart';

/// Broad classification of a mounted storage volume.
enum StorageVolumeKind { internal, sdCard, usb, other }

/// Failure when querying or ejecting a storage volume.
class StorageException implements Exception {
  const StorageException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Snapshot of a mounted storage volume.
@immutable
class StorageVolume {
  const StorageVolume({
    required this.id,
    required this.device,
    required this.mountPoint,
    required this.label,
    required this.kind,
    required this.totalBytes,
    required this.freeBytes,
    required this.removable,
  });

  /// Stable identifier within the backend.
  final String id;

  /// Block device path (e.g. `/dev/mmcblk0p1`).
  final String device;

  /// Active mount point (e.g. `/run/media/bazzite/SDCARD`).
  final String mountPoint;

  /// Human-readable label for display.
  final String label;

  /// Volume classification.
  final StorageVolumeKind kind;

  /// Total capacity in bytes (0 when unknown).
  final int totalBytes;

  /// Available free space in bytes (0 when unknown).
  final int freeBytes;

  /// Whether the backing device is reported as removable.
  final bool removable;

  @override
  bool operator ==(Object other) =>
      other is StorageVolume &&
      other.id == id &&
      other.device == device &&
      other.mountPoint == mountPoint &&
      other.label == label &&
      other.kind == kind &&
      other.totalBytes == totalBytes &&
      other.freeBytes == freeBytes &&
      other.removable == removable;

  @override
  int get hashCode => Object.hash(
    id,
    device,
    mountPoint,
    label,
    kind,
    totalBytes,
    freeBytes,
    removable,
  );

  @override
  String toString() =>
      'StorageVolume($id, label=$label, kind=${kind.name}, '
      '$freeBytes/$totalBytes, removable=$removable)';
}

/// Contract for enumerating and ejecting mounted storage volumes.
abstract interface class StoragePort {
  /// Returns currently mounted real storage volumes.
  Future<List<StorageVolume>> listVolumes();

  /// Safely unmounts [volume]. Throws [StorageException] if not removable or
  /// if unmounting fails.
  Future<void> eject(StorageVolume volume);

  Future<void> dispose();
}

/// Inert backend for platforms without storage management support.
class UnsupportedStorage implements StoragePort {
  const UnsupportedStorage();

  @override
  Future<List<StorageVolume>> listVolumes() async => const [];

  @override
  Future<void> eject(StorageVolume volume) async {
    throw const StorageException('Storage management is not supported');
  }

  @override
  Future<void> dispose() async {}
}
