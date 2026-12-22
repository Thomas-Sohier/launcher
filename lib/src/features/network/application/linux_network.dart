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
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/network/application/network_port.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/shared/async/state_watch.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// How often the Wi-Fi signal is read again; nothing is polled on a cable.
const wifiSignalPollInterval = Duration(seconds: 30);

/// Polling when netlink is unavailable: a cable unplugged shows within it.
const networkFallbackPollInterval = Duration(seconds: 5);

class LinuxNetwork implements NetworkPort {
  /// [root] replaces `/` and [changes] the kernel notifications, so tests
  /// read a fake tree.
  LinuxNetwork({String root = '/', Stream<void> Function()? changes})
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
    logger: Log.network,
  );

  /// One reading. Never throws: an unreadable state is [NetworkUnknown].
  Future<NetworkStatus> status() async {
    try {
      return await _status();
    } on FileSystemException catch (e) {
      Log.network.warning('network status unreadable', e);
      return const NetworkUnknown();
    }
  }

  Future<NetworkStatus> _status() async {
    final interfaces = await _interfaces();
    final physical = [
      for (final name in interfaces)
        if (await _exists(p.join('sys', 'class', 'net', name, 'device'))) name,
    ];
    final wireless = {
      for (final name in interfaces)
        if (await _isWireless(name)) name,
    };
    final up = {
      for (final name in physical)
        if (await _operstate(name) == 'up') name,
    };

    final route = await _defaultRoute();
    if (route == null ||
        (physical.contains(route.name) && !up.contains(route.name))) {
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
    final carrier = physical.contains(route.name)
        ? route.name
        : up.where((name) => !wireless.contains(name)).firstOrNull ??
              up.firstOrNull;
    if (carrier == null) return const NetworkWired();
    final address = await _address(route.gatewayPrefix);
    if (!wireless.contains(carrier)) return NetworkWired(address: address);
    return NetworkWireless(signal: await _signal(carrier), address: address);
  }

  Future<List<String>> _interfaces() async {
    final directory = Directory(p.join(_root, 'sys', 'class', 'net'));
    final names = await directory
        .list(followLinks: false)
        .map((entry) => entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty))
        .where((name) => name != 'lo')
        .toList();
    return names..sort();
  }

  Future<bool> _exists(String path) async =>
      await FileSystemEntity.type(p.join(_root, path)) !=
      FileSystemEntityType.notFound;

  Future<bool> _isWireless(String name) async =>
      await _exists(p.join('sys', 'class', 'net', name, 'wireless')) ||
      await _exists(p.join('sys', 'class', 'net', name, 'phy80211'));

  Future<String?> _operstate(String name) =>
      _read(p.join('sys', 'class', 'net', name, 'operstate'));

  Future<String?> _read(String path) async {
    final file = File(p.join(_root, path));
    if (!await file.exists()) return null;
    return (await file.readAsString()).trim();
  }

  /// Interface of the IPv4 default route with the lowest metric, else of an
  /// IPv6 one. For IPv4 the gateway's network is kept too: the address of this
  /// machine is looked for on it first.
  Future<({String name, String? gatewayPrefix})?> _defaultRoute() async {
    final v4 = await _read(p.join('proc', 'net', 'route'));
    if (v4 != null) {
      final routes = <({String name, int metric, String? gateway})>[];
      for (final line in v4.split('\n').skip(1)) {
        final f = line.trim().split(RegExp(r'\s+'));
        if (f.length < 8) continue;
        final flags = int.tryParse(f[3], radix: 16) ?? 0;
        // RTF_UP; destination and mask 0.0.0.0.
        if (f[1] == '00000000' && f[7] == '00000000' && flags & 0x1 != 0) {
          routes.add((
            name: f[0],
            metric: int.tryParse(f[6]) ?? 0,
            gateway: _gatewayPrefix(f[2]),
          ));
        }
      }
      routes.sort((a, b) => a.metric.compareTo(b.metric));
      if (routes.isNotEmpty) {
        return (name: routes.first.name, gatewayPrefix: routes.first.gateway);
      }
    }
    final v6 = await _read(p.join('proc', 'net', 'ipv6_route'));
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
          return (name: f[9], gatewayPrefix: null);
        }
      }
    }
    return null;
  }

  /// `/proc/net/route` writes the gateway little-endian in hex (`0101A8C0`):
  /// `192.168.1.1`. Its first three octets are the network this machine sits
  /// on, which is where its own address is.
  static String? _gatewayPrefix(String hex) {
    if (hex.length != 8) return null;
    final octets = <int>[];
    for (var i = 6; i >= 0; i -= 2) {
      final octet = int.tryParse(hex.substring(i, i + 2), radix: 16);
      if (octet == null) return null;
      octets.add(octet);
    }
    if (octets.every((octet) => octet == 0)) return null;
    return '${octets.take(3).join('.')}.';
  }

  static final _ipv4Line = RegExp(r'^\|-- (\d{1,3}(?:\.\d{1,3}){3})$');

  /// IPv4 address of this machine: a `/32 host LOCAL` entry of the kernel's
  /// routing trie. That file does not name interfaces, so an address on the
  /// gateway's network wins when the host has several (bridges, containers);
  /// the first non-loopback one otherwise.
  Future<String?> _address(String? gatewayPrefix) async {
    final trie = await _read(p.join('proc', 'net', 'fib_trie'));
    if (trie == null) return null;
    final local = <String>[];
    String? address;
    for (final raw in trie.split('\n')) {
      final line = raw.trim();
      if (line == '/32 host LOCAL' &&
          address != null &&
          !address.startsWith('127.')) {
        local.add(address);
      }
      address = _ipv4Line.firstMatch(line)?.group(1);
    }
    if (local.isEmpty) return null;
    if (gatewayPrefix != null) {
      for (final candidate in local) {
        if (candidate.startsWith(gatewayPrefix)) return candidate;
      }
    }
    return local.first;
  }

  Future<double?> _signal(String name) async {
    final table = await _read(p.join('proc', 'net', 'wireless'));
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
