// A WireGuard configuration received as text: what the launcher checks and
// shows before the machine takes it.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/network/application/network_exception.dart';

/// Whether a tunnel can have this name: it becomes a network interface.
bool isWireGuardName(String name) =>
    RegExp(r'^[A-Za-z0-9_.=+-]{1,15}$').hasMatch(name) &&
    name != '.' &&
    name != '..';

@immutable
class WireGuardConfig {
  const WireGuardConfig._({
    required this.name,
    required this.text,
    required this.servers,
    required this.addresses,
    required this.routesEverything,
  });

  /// Throws [NetworkException] when [name] or [text] cannot make a tunnel.
  factory WireGuardConfig.parse({required String name, required String text}) {
    if (!isWireGuardName(name)) {
      throw const NetworkException(
        'Tunnel name: 15 characters at most, without spaces or accents',
      );
    }
    // Files written on Windows, or saved with a byte order mark.
    final clean = text
        .replaceFirst('\uFEFF', '')
        .replaceAll(RegExp(r'\r\n?'), '\n')
        .trim();
    final interfaces = <_Section>[];
    final peers = <_Section>[];
    _Section? section;
    for (final raw in clean.split('\n')) {
      final line = raw.split('#').first.trim();
      if (line.isEmpty) continue;
      final equals = line.indexOf('=');
      switch (line.toLowerCase()) {
        case '[interface]':
          interfaces.add(section = {});
        case '[peer]':
          peers.add(section = {});
        case _ when section != null && equals > 0:
          section
              .putIfAbsent(line.substring(0, equals).trim().toLowerCase(), () {
                return [];
              })
              .addAll([
                for (final value in line.substring(equals + 1).split(','))
                  if (value.trim().isNotEmpty) value.trim(),
              ]);
        case _:
          throw _notWireGuard;
      }
    }
    if (interfaces.length != 1 ||
        peers.isEmpty ||
        !_isKey(interfaces.single['privatekey']) ||
        !peers.every((peer) => _isKey(peer['publickey']))) {
      throw _notWireGuard;
    }
    final servers = [for (final peer in peers) ...?peer['endpoint']];
    final addresses = interfaces.single['address'] ?? const <String>[];
    // Shown to the player as they came: nothing but what they can be.
    if (!servers.every(_server.hasMatch) || !addresses.every(_range.hasMatch)) {
      throw _notWireGuard;
    }
    return WireGuardConfig._(
      name: name,
      text: '$clean\n',
      servers: List.unmodifiable(servers),
      addresses: List.unmodifiable(addresses),
      routesEverything: peers.any(
        (peer) => (peer['allowedips'] ?? const []).any(
          // Halves are the usual way to cover everything without /0.
          (range) => range.endsWith('/0') || range.endsWith('/1'),
        ),
      ),
    );
  }

  static const _notWireGuard = NetworkException(
    'This is not a complete WireGuard configuration',
  );

  static final _server = RegExp(r'^[A-Za-z0-9_.:%\[\]-]{1,120}$');
  static final _range = RegExp(r'^[0-9A-Fa-f.:]{1,45}(/\d{1,3})?$');

  static bool _isKey(List<String>? values) {
    if (values == null || values.length != 1) return false;
    try {
      return base64.decode(values.single).length == 32;
    } on FormatException {
      return false;
    }
  }

  final String name;

  /// The whole configuration, private key included: never shown nor logged.
  final String text;

  /// Where the tunnel goes (`vpn.example.com:51820`), one per peer with one.
  final List<String> servers;

  /// What this machine is called inside the tunnel.
  final List<String> addresses;

  /// The whole traffic of the machine goes through it.
  final bool routesEverything;

  @override
  bool operator ==(Object other) =>
      other is WireGuardConfig && other.name == name && other.text == text;

  @override
  int get hashCode => Object.hash(name, text);

  @override
  String toString() => 'WireGuardConfig($name)';
}

typedef _Section = Map<String, List<String>>;
