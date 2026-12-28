// Pure-async Linux storage backend reading `/proc/mounts`, sysfs block
// removability, `df -B1 -P`, and `udisksctl unmount -b <device>`.
//
// Zero synchronous I/O: all filesystem reads go through [SysfsFs], executable
// discovery through [ProgramProbe], and subprocess calls through
// [CommandRunner].

import 'dart:io';

import 'package:launcher_hardware/src/storage_port.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:path/path.dart' as p;

class LinuxStorage implements StoragePort {
  LinuxStorage({
    SysfsFs? fs,
    CommandRunner? runner,
    ProgramProbe? probe,
    String root = '/',
  }) : _fs = fs ?? const LinuxSysfsFs(),
       _run = runner ?? Process.run,
       _hasInjectedRunner = runner != null,
       _probe = probe ?? ProgramProbe(),
       _root = root;

  static const Set<String> _supportedFsTypes = {
    'ext4',
    'btrfs',
    'xfs',
    'vfat',
    'exfat',
    'ntfs',
    'ntfs3',
    'f2fs',
  };

  static final RegExp _dfLinePattern = RegExp(
    r'^(\S+)\s+(\d+)\s+(\d+)\s+(\d+)\s+\S+\s+(.+)$',
  );

  static final RegExp _nvmePartitionPattern = RegExp(r'^(nvme\d+n\d+)p\d+$');
  static final RegExp _mmcPartitionPattern = RegExp(r'^(mmcblk\d+)p\d+$');
  static final RegExp _scsiPartitionPattern = RegExp(r'^([a-z]+)\d+$');

  final SysfsFs _fs;
  final CommandRunner _run;
  final bool _hasInjectedRunner;
  final ProgramProbe _probe;
  final String _root;

  @override
  Future<List<StorageVolume>> listVolumes() async {
    final mountsPath = p.posix.join(_root, 'proc', 'mounts');
    final rawMounts = await _fs.read(mountsPath);
    if (rawMounts == null || rawMounts.trim().isEmpty) return const [];

    final entries = _parseMounts(rawMounts);
    if (entries.isEmpty) return const [];

    final mountPoints = [for (final entry in entries) entry.mountPoint];
    final sizes = await _readSizes(mountPoints);

    final volumes = <StorageVolume>[];
    for (final entry in entries) {
      final baseDevice = _baseBlockDevice(entry.device);
      final removable = await _isRemovable(baseDevice);
      final kind = _classify(
        mountPoint: entry.mountPoint,
        baseDevice: baseDevice,
        removable: removable,
      );
      final size = sizes[entry.mountPoint];
      volumes.add(
        StorageVolume(
          id: '${entry.device}@${entry.mountPoint}',
          device: entry.device,
          mountPoint: entry.mountPoint,
          label: _labelFor(entry.mountPoint, baseDevice, entry.device),
          kind: kind,
          totalBytes: size?.total ?? 0,
          freeBytes: size?.free ?? 0,
          removable: removable,
        ),
      );
    }

    return List<StorageVolume>.unmodifiable(volumes);
  }

  @override
  Future<void> eject(StorageVolume volume) async {
    if (!volume.removable) {
      throw const StorageException('Volume is not removable');
    }
    if (!await _probe.has('udisksctl')) {
      throw const StorageException('udisksctl is not available');
    }
    try {
      await _run.checked(['udisksctl', 'unmount', '-b', volume.device]);
    } on CommandException catch (e) {
      throw StorageException(e.message);
    }
  }

  @override
  Future<void> dispose() async {}

  List<_MountEntry> _parseMounts(String rawMounts) {
    final byDevice = <String, _MountEntry>{};
    final seenMounts = <String>{};

    for (final rawLine in rawMounts.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final parts = line.split(RegExp(r'\s+'));
      if (parts.length < 3) continue;

      final device = _unescapeMountField(parts[0]);
      final mountPoint = p.posix.normalize(_unescapeMountField(parts[1]));
      final fsType = parts[2].toLowerCase();

      if (!_supportedFsTypes.contains(fsType)) continue;
      if (!_isEligibleMount(mountPoint)) continue;
      if (!seenMounts.add(mountPoint)) continue;

      final existing = byDevice[device];
      if (existing != null) {
        // Prefer `/` when the same device is mounted multiple times.
        if (mountPoint == '/' && existing.mountPoint != '/') {
          byDevice[device] = _MountEntry(
            device: device,
            mountPoint: mountPoint,
          );
        }
        continue;
      }

      byDevice[device] = _MountEntry(device: device, mountPoint: mountPoint);
    }

    final result = byDevice.values.toList()
      ..sort((a, b) {
        if (a.mountPoint == '/') return -1;
        if (b.mountPoint == '/') return 1;
        return a.mountPoint.compareTo(b.mountPoint);
      });
    return result;
  }

  Future<Map<String, ({int total, int free})>> _readSizes(
    List<String> mountPoints,
  ) async {
    if (mountPoints.isEmpty) return const {};
    if (!_hasInjectedRunner && !await _probe.has('df')) return const {};

    final String output;
    try {
      output = await _run.checked(['df', '-B1', '-P', ...mountPoints]);
    } on CommandException {
      return const {};
    }

    final sizes = <String, ({int total, int free})>{};
    for (final rawLine in output.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final match = _dfLinePattern.firstMatch(line);
      if (match == null) continue;
      final total = int.tryParse(match.group(2)!);
      final free = int.tryParse(match.group(4)!);
      final mountPoint = p.posix.normalize(match.group(5)!.trim());
      if (total == null || free == null || total < 0 || free < 0) continue;
      sizes[mountPoint] = (total: total, free: free);
    }
    return sizes;
  }

  Future<bool> _isRemovable(String baseDevice) async {
    if (baseDevice.isEmpty) return false;
    final raw = await _fs.read(
      p.posix.join(_root, 'sys', 'block', baseDevice, 'removable'),
    );
    return raw?.trim() == '1';
  }

  static bool _isEligibleMount(String mountPoint) =>
      mountPoint == '/' ||
      _isUnder(mountPoint, '/run/media') ||
      _isUnder(mountPoint, '/media') ||
      _isUnder(mountPoint, '/mnt');

  static bool _isUnder(String path, String parent) =>
      path.startsWith('$parent/') && path.length > parent.length + 1;

  static StorageVolumeKind _classify({
    required String mountPoint,
    required String baseDevice,
    required bool removable,
  }) {
    if (mountPoint == '/') return StorageVolumeKind.internal;
    if (baseDevice.startsWith('mmcblk') ||
        mountPoint.toLowerCase().contains('sd')) {
      return StorageVolumeKind.sdCard;
    }
    if (removable) return StorageVolumeKind.usb;
    return StorageVolumeKind.internal;
  }

  static String _labelFor(String mountPoint, String baseDevice, String device) {
    if (mountPoint == '/') return 'Internal';
    final base = p.posix.basename(mountPoint);
    if (base.isNotEmpty && base != '/') return base;
    if (baseDevice.isNotEmpty) return baseDevice;
    return device;
  }

  static String _baseBlockDevice(String device) {
    final name = p.posix.basename(device);
    final nvme = _nvmePartitionPattern.firstMatch(name);
    if (nvme != null) return nvme.group(1)!;
    final mmc = _mmcPartitionPattern.firstMatch(name);
    if (mmc != null) return mmc.group(1)!;
    final scsi = _scsiPartitionPattern.firstMatch(name);
    if (scsi != null) return scsi.group(1)!;
    return name;
  }

  static String _unescapeMountField(String field) => field
      .replaceAll(r'\040', ' ')
      .replaceAll(r'\011', '\t')
      .replaceAll(r'\012', '\n')
      .replaceAll(r'\134', r'\');
}

final class _MountEntry {
  const _MountEntry({required this.device, required this.mountPoint});

  final String device;
  final String mountPoint;
}
