// What the About page tells about the machine the launcher runs on.
//
// This is the contract's own object (AGENTS.md § Portabilité): no path, no
// command, no `/proc`, no exit code. A backend fills what it can read and
// leaves the rest null, so a platform without a full backend still shows what
// it knows instead of failing.

import 'package:flutter/foundation.dart';

@immutable
class SystemInfo {
  const SystemInfo({
    this.machine,
    this.operatingSystem,
    this.kernel,
    this.uptime,
    this.diskFreeBytes,
    this.diskTotalBytes,
  });

  /// Host name, as the machine calls itself.
  final String? machine;

  /// Distribution or OS, as it names itself ("Debian GNU/Linux 12 (bookworm)").
  final String? operatingSystem;

  /// Kernel release ("6.1.0-13-amd64").
  final String? kernel;

  /// Time since the machine booted.
  final Duration? uptime;

  /// Free space of the filesystem the launcher runs from, and its size.
  final int? diskFreeBytes;
  final int? diskTotalBytes;

  @override
  bool operator ==(Object other) =>
      other is SystemInfo &&
      other.machine == machine &&
      other.operatingSystem == operatingSystem &&
      other.kernel == kernel &&
      other.uptime == uptime &&
      other.diskFreeBytes == diskFreeBytes &&
      other.diskTotalBytes == diskTotalBytes;

  @override
  int get hashCode => Object.hash(
    machine,
    operatingSystem,
    kernel,
    uptime,
    diskFreeBytes,
    diskTotalBytes,
  );

  @override
  String toString() =>
      'SystemInfo($machine, $operatingSystem, $kernel, $uptime, '
      '$diskFreeBytes/$diskTotalBytes)';
}
