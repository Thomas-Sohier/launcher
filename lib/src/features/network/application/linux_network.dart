// Linux network backend: read-only, from the kernel's own files.
//
// - the default route (`/proc/net/route`, then `/proc/net/ipv6_route`) says
//   whether the machine is online and through which interface;
// - `/sys/class/net/<if>/wireless` (or `phy80211`) marks a Wi-Fi interface,
//   `device` a physical one — bridges, VPN tunnels and bonds have none, so
//   their medium is taken from the physical interface that is up;
// - `/proc/net/wireless` gives the link quality, out of 70 on mac80211.
//
// The kernel's netlink route notifications (link up/down, cable, default
// route) trigger a new reading; the Wi-Fi signal has no such event and is
// polled slowly while on Wi-Fi.
//
// No NetworkManager, no D-Bus, no process: works the same on a bare kiosk.

import 'dart:io';

import 'package:launcher_linux_ffi/netlink.dart';
import 'package:switch_launcher/src/features/network/application/network_port.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/shared/async/state_watch.dart';

/// How often the Wi-Fi signal is read again; nothing is polled on a cable.
const wifiSignalPollInterval = Duration(seconds: 30);

/// Polling when netlink is unavailable: a cable unplugged shows within it.
const networkFallbackPollInterval = Duration(seconds: 5);

class LinuxNetwork implements NetworkPort {
  /// [root] replaces `/` and [changes] the kernel notifications, so tests
  /// read a fake tree.
  LinuxNetwork({String root = '', Stream<void> Function()? changes})
    : _root = root,
      _changes = changes ?? KernelEvents.networkChanges;

  final String _root;
  final Stream<void> Function() _changes;

  @override
  Stream<NetworkStatus> watch() => watchState(
    read: status,
    changes: _changes(),
    pollEvery: (status) =>
        status is NetworkWireless ? wifiSignalPollInterval : null,
    fallback: networkFallbackPollInterval,
    name: 'LinuxNetwork',
  );

  /// One reading. Never throws: an unreadable state is [NetworkUnknown].
  Future<NetworkStatus> status() async {
    try {
      return await _status();
    } on FileSystemException {
      return const NetworkUnknown();
    }
  }

  Future<NetworkStatus> _status() async {
    final interfaces = await _interfaces();
    final physical = [
      for (final name in interfaces)
        if (await _exists('/sys/class/net/$name/device')) name,
    ];
    final wireless = {
      for (final name in interfaces)
        if (await _isWireless(name)) name,
    };
    final up = {
      for (final name in physical)
        if (await _operstate(name) == 'up') name,
    };

    final route = await _defaultRouteInterface();
    if (route == null || (physical.contains(route) && !up.contains(route))) {
      // Offline: show the medium the machine would use.
      final wiredUp = up.where((name) => !wireless.contains(name));
      final medium = wiredUp.isNotEmpty
          ? NetworkMedium.wired
          : wireless.isNotEmpty
          ? NetworkMedium.wireless
          : physical.isNotEmpty
          ? NetworkMedium.wired
          : null;
      return NetworkOffline(medium: medium);
    }

    // A bridge or a tunnel: the medium is the physical link underneath,
    // preferring a cable when both are up.
    final carrier = physical.contains(route)
        ? route
        : up.where((name) => !wireless.contains(name)).firstOrNull ??
              up.firstOrNull;
    if (carrier == null || !wireless.contains(carrier)) {
      return const NetworkWired();
    }
    return NetworkWireless(signal: await _signal(carrier));
  }

  Future<List<String>> _interfaces() async {
    final directory = Directory('$_root/sys/class/net');
    final names = await directory
        .list(followLinks: false)
        .map((entry) => entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty))
        .where((name) => name != 'lo')
        .toList();
    return names..sort();
  }

  Future<bool> _exists(String path) async =>
      await FileSystemEntity.type('$_root$path') !=
      FileSystemEntityType.notFound;

  Future<bool> _isWireless(String name) async =>
      await _exists('/sys/class/net/$name/wireless') ||
      await _exists('/sys/class/net/$name/phy80211');

  Future<String?> _operstate(String name) =>
      _read('/sys/class/net/$name/operstate');

  Future<String?> _read(String path) async {
    final file = File('$_root$path');
    if (!await file.exists()) return null;
    return (await file.readAsString()).trim();
  }

  /// Interface of the IPv4 default route with the lowest metric, else of an
  /// IPv6 one.
  Future<String?> _defaultRouteInterface() async {
    final v4 = await _read('/proc/net/route');
    if (v4 != null) {
      final routes = <({String name, int metric})>[];
      for (final line in v4.split('\n').skip(1)) {
        final f = line.trim().split(RegExp(r'\s+'));
        if (f.length < 8) continue;
        final flags = int.tryParse(f[3], radix: 16) ?? 0;
        // RTF_UP; destination and mask 0.0.0.0.
        if (f[1] == '00000000' && f[7] == '00000000' && flags & 0x1 != 0) {
          routes.add((name: f[0], metric: int.tryParse(f[6]) ?? 0));
        }
      }
      routes.sort((a, b) => a.metric.compareTo(b.metric));
      if (routes.isNotEmpty) return routes.first.name;
    }
    final v6 = await _read('/proc/net/ipv6_route');
    if (v6 != null) {
      for (final line in v6.split('\n')) {
        final f = line.trim().split(RegExp(r'\s+'));
        if (f.length < 10) continue;
        final flags = int.tryParse(f[8], radix: 16) ?? 0;
        // ::/0, RTF_UP and not RTF_REJECT (the "unreachable" route on lo).
        if (f[0] == '0' * 32 &&
            f[1] == '00' &&
            flags & 0x1 != 0 &&
            flags & 0x200 == 0 &&
            f[9] != 'lo') {
          return f[9];
        }
      }
    }
    return null;
  }

  Future<double?> _signal(String name) async {
    final table = await _read('/proc/net/wireless');
    if (table == null) return null;
    for (final line in table.split('\n')) {
      final f = line.trim().split(RegExp(r'\s+'));
      if (f.length < 3 || f[0] != '$name:') continue;
      final link = double.tryParse(f[2].replaceAll('.', ''));
      return link == null ? null : (link / 70).clamp(0.0, 1.0);
    }
    return null;
  }
}
