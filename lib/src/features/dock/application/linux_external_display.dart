// Linux DRM sysfs implementation of [ExternalDisplayPort].
//
// Reads `/sys/class/drm` (or an injected directory in tests) for `card*-*`
// connectors excluding `eDP-*` (internal panel) and `Writeback-*` (virtual),
// and checks whether their `status` file trims to `connected`. The kernel's
// `drm` uevents, sent on each hotplug, trigger a new reading; without them a
// slow poll takes over.

import 'dart:io';

import 'package:launcher_linux_ffi/netlink.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/dock/application/external_display_port.dart';
import 'package:switch_launcher/src/shared/async/state_watch.dart';

/// Polling when uevents are unavailable: a screen plugged in shows within it.
const externalDisplayFallbackPollInterval = Duration(seconds: 15);

class LinuxExternalDisplay implements ExternalDisplayPort {
  /// [drmPath] replaces `/sys/class/drm` and [changes] the kernel
  /// notifications.
  LinuxExternalDisplay({
    String drmPath = '/sys/class/drm',
    Stream<void> Function()? changes,
  }) : _drmPath = drmPath,
       _changes = changes ?? (() => KernelEvents.deviceChanges('drm'));

  static final RegExp _connectorPattern = RegExp(r'^card[^-]+-(.+)$');

  final String _drmPath;
  final Stream<void> Function() _changes;

  /// One reading. Never throws.
  Future<bool> isExternalConnected() async {
    final dir = Directory(_drmPath);
    final List<FileSystemEntity> entries;
    try {
      entries = await dir.list(followLinks: false).toList();
    } on FileSystemException {
      return false;
    }

    for (final entry in entries) {
      final name = p.basename(entry.path);
      final match = _connectorPattern.firstMatch(name);
      if (match == null) continue;
      final connector = match.group(1)!;
      if (connector.startsWith('eDP-') || connector.startsWith('Writeback-')) {
        continue;
      }
      final statusFile = File(p.join(entry.path, 'status'));
      try {
        final status = (await statusFile.readAsString()).trim();
        if (status == 'connected') return true;
      } on FileSystemException {
        continue;
      }
    }
    return false;
  }

  @override
  Stream<bool> watchExternalConnected() => watchState(
    read: isExternalConnected,
    changes: _changes(),
    pollEvery: (_) => null,
    fallback: externalDisplayFallbackPollInterval,
    name: 'LinuxExternalDisplay',
  );
}
