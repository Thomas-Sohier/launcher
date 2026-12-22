// Linux backend of the About page: the kernel's own files, and `df` for the
// free space. No D-Bus, no process besides `df`, nothing to install.
//
// - `/proc/sys/kernel/hostname` and `osrelease`: the host name and the kernel;
// - `/etc/os-release` `PRETTY_NAME`: the distribution as it names itself;
// - `/proc/uptime` first field: seconds since boot;
// - `df -P -k <path>`: POSIX format, one line per filesystem, 1024-byte blocks.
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

  /// Filesystem whose free space is reported: the one holding the launcher.
  final String diskPath;

  final CommandRunner _run;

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

  /// `df -P -k` output, in bytes. A missing `df` or a refused mount leaves the
  /// row empty rather than showing a wrong figure.
  Future<({int? free, int? total})> _disk() async {
    final String output;
    try {
      output = await _run.checked(['df', '-P', '-k', diskPath]);
    } on CommandException {
      return (free: null, total: null);
    }
    final lines = output
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    // Header, then one line per filesystem: `dev total used free capacity`.
    for (final line in lines.skip(1)) {
      final fields = line.split(RegExp(r'\s+'));
      if (fields.length < 4) continue;
      final total = int.tryParse(fields[1]);
      final free = int.tryParse(fields[3]);
      if (total == null || free == null) continue;
      return (free: free * 1024, total: total * 1024);
    }
    return (free: null, total: null);
  }
}
