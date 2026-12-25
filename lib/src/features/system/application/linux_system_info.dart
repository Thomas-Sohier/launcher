// Linux backend of the About page: the kernel's own files, and `df` for the
// storage volumes. No D-Bus, no process besides `df`, nothing to install.
//
// - `/proc/sys/kernel/hostname` and `osrelease`: the host name and the kernel;
// - `/etc/os-release` `PRETTY_NAME`: the distribution as it names itself;
// - `/proc/uptime` first field: seconds since boot;
// - `df -P -k`: POSIX format, one line per filesystem, 1024-byte blocks.
//   Pseudo-filesystems are ignored and ostree/btrfs subvolumes sharing the
//   same block device are deduplicated.
//
// [root] replaces `/` so tests read a fake tree, and the runner is injectable
// so no test runs `df`.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/system/application/system_info_port.dart';
import 'package:switch_launcher/src/features/system/models/system_info.dart';
import 'package:switch_launcher/src/shared/system/command_runner.dart';

class LinuxSystemInfo implements SystemInfoPort {
  LinuxSystemInfo({
    String root = '/',
    this.diskPath = '/',
    CommandRunner? runner,
  }) : _root = root,
       _run = runner ?? Process.run;

  final String _root;

  /// Filesystem treated as the internal root volume (`/` by default).
  final String diskPath;

  final CommandRunner _run;

  /// POSIX `df -P -k` row: `filesystem blocks used available capacity mount`.
  /// Mount points may contain spaces (e.g. `/run/media/bazzite/My Games`).
  static final RegExp _dfLinePattern = RegExp(
    r'^(\S+)\s+(\d+)\s+(\d+)\s+(\d+)\s+\S+\s+(.+)$',
  );

  static const Set<String> _pseudoFilesystems = {
    'autofs',
    'binfmt_misc',
    'bpf',
    'configfs',
    'debugfs',
    'devpts',
    'devtmpfs',
    'efivarfs',
    'fuse.portal',
    'fusectl',
    'hugetlbfs',
    'mqueue',
    'none',
    'nsfs',
    'overlay',
    'portal',
    'proc',
    'pstore',
    'ramfs',
    'rpc_pipefs',
    'securityfs',
    'squashfs',
    'sysfs',
    'tmpfs',
    'tracefs',
    'udev',
  };

  @override
  Future<SystemInfo> read() async {
    final disk = await _disk();
    return SystemInfo(
      machine: await _text(p.join('proc', 'sys', 'kernel', 'hostname')),
      operatingSystem: await _prettyName(),
      kernel: await _text(p.join('proc', 'sys', 'kernel', 'osrelease')),
      uptime: await _uptime(),
      diskFreeBytes: disk.free,
      diskTotalBytes: disk.total,
      volumes: disk.volumes,
    );
  }

  /// First line of a file, trimmed; null when it cannot be read.
  Future<String?> _text(String path) async {
    try {
      final lines = await File(p.join(_root, path)).readAsLines();
      final first = lines.isEmpty ? '' : lines.first.trim();
      return first.isEmpty ? null : first;
    } on FileSystemException {
      return null;
    }
  }

  Future<String?> _prettyName() async {
    try {
      for (final line in await File(
        p.join(_root, 'etc', 'os-release'),
      ).readAsLines()) {
        if (!line.startsWith('PRETTY_NAME=')) continue;
        final value = line.substring('PRETTY_NAME='.length).trim();
        final unquoted = value.replaceAll(RegExp(r'''^["']|["']$'''), '');
        if (unquoted.isNotEmpty) return unquoted;
      }
    } on FileSystemException {
      return null;
    }
    return null;
  }

  Future<Duration?> _uptime() async {
    final line = await _text(p.join('proc', 'uptime'));
    final seconds = line?.split(' ').first;
    final value = seconds == null ? null : double.tryParse(seconds);
    if (value == null) return null;
    return Duration(milliseconds: (value * 1000).round());
  }

  /// `df -P -k` output parsed into storage volumes and root free/total bytes.
  /// A missing `df` or a failed invocation leaves the fields empty without
  /// failing the read.
  Future<({int? free, int? total, List<StorageVolume> volumes})> _disk() async {
    final String output;
    try {
      output = await _run.checked(['df', '-P', '-k']);
    } on CommandException {
      return (free: null, total: null, volumes: const <StorageVolume>[]);
    }

    final targetRoot = p.posix.normalize(diskPath);
    final byDevice = <String, List<_DfRow>>{};

    for (final rawLine in output.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final match = _dfLinePattern.firstMatch(line);
      if (match == null) continue;

      final device = match.group(1)!;
      final totalBlocks = int.tryParse(match.group(2)!);
      final freeBlocks = int.tryParse(match.group(4)!);
      final mountPoint = p.posix.normalize(match.group(5)!.trim());
      if (totalBlocks == null || freeBlocks == null || totalBlocks <= 0) {
        continue;
      }

      if (_isPseudoFs(device)) continue;
      final isRootMount = mountPoint == targetRoot;
      if (!isRootMount) {
        if (!device.startsWith('/dev/')) continue;
        if (device.startsWith('/dev/loop')) continue;
      }

      byDevice
          .putIfAbsent(device, () => <_DfRow>[])
          .add(
            _DfRow(
              device: device,
              freeBytes: freeBlocks * 1024,
              totalBytes: totalBlocks * 1024,
              mountPoint: mountPoint,
            ),
          );
    }

    int? rootFree;
    int? rootTotal;
    StorageVolume? internalRoot;
    final otherInternal = <StorageVolume>[];
    final removable = <StorageVolume>[];

    for (final rows in byDevice.values) {
      final rootRow = _firstWhereOrNull(
        rows,
        (row) => row.mountPoint == targetRoot,
      );
      if (rootRow != null) {
        rootFree = rootRow.freeBytes;
        rootTotal = rootRow.totalBytes;
        internalRoot = StorageVolume(
          label: 'Internal',
          freeBytes: rootRow.freeBytes,
          totalBytes: rootRow.totalBytes,
        );
        continue;
      }

      final removableRow = _firstWhereOrNull(
        rows,
        (row) => _isRemovableMount(row.mountPoint),
      );
      if (removableRow != null) {
        final label = p.posix.basename(removableRow.mountPoint);
        if (label.isNotEmpty) {
          removable.add(
            StorageVolume(
              label: label,
              freeBytes: removableRow.freeBytes,
              totalBytes: removableRow.totalBytes,
              isRemovable: true,
            ),
          );
        }
        continue;
      }

      final userRow = _firstWhereOrNull(
        rows,
        (row) => !_isSystemMount(row.mountPoint),
      );
      if (userRow != null) {
        final label = p.posix.basename(userRow.mountPoint);
        if (label.isNotEmpty) {
          otherInternal.add(
            StorageVolume(
              label: label,
              freeBytes: userRow.freeBytes,
              totalBytes: userRow.totalBytes,
            ),
          );
        }
      }
    }

    final volumes = List<StorageVolume>.unmodifiable([
      ?internalRoot,
      ...otherInternal,
      ...removable,
    ]);

    return (free: rootFree, total: rootTotal, volumes: volumes);
  }

  static bool _isPseudoFs(String device) {
    final lower = device.toLowerCase();
    if (_pseudoFilesystems.contains(lower)) return true;
    if (lower.startsWith('cgroup')) return true;
    if (lower.startsWith('fuse.')) return true;
    return false;
  }

  static bool _isRemovableMount(String mountPoint) =>
      _isUnder(mountPoint, '/run/media') ||
      _isUnder(mountPoint, '/media') ||
      _isUnder(mountPoint, '/mnt');

  static bool _isSystemMount(String mountPoint) =>
      _isSameOrUnder(mountPoint, '/boot') ||
      _isSameOrUnder(mountPoint, '/efi') ||
      _isSameOrUnder(mountPoint, '/sysroot') ||
      _isSameOrUnder(mountPoint, '/dev') ||
      _isSameOrUnder(mountPoint, '/proc') ||
      _isSameOrUnder(mountPoint, '/sys') ||
      _isSameOrUnder(mountPoint, '/run');

  static bool _isUnder(String path, String parent) =>
      path.startsWith('$parent/') && path.length > parent.length + 1;

  static bool _isSameOrUnder(String path, String target) =>
      path == target || path.startsWith('$target/');

  static T? _firstWhereOrNull<T>(List<T> items, bool Function(T) predicate) {
    for (final item in items) {
      if (predicate(item)) return item;
    }
    return null;
  }
}

final class _DfRow {
  const _DfRow({
    required this.device,
    required this.freeBytes,
    required this.totalBytes,
    required this.mountPoint,
  });

  final String device;
  final int freeBytes;
  final int totalBytes;
  final String mountPoint;
}
