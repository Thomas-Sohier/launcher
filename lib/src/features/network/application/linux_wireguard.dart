// WireGuard tunnels through NetworkManager, which has them built in: no
// `wg-quick`, no root.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/network/application/network_exception.dart';
import 'package:switch_launcher/src/features/network/application/network_manager.dart';
import 'package:switch_launcher/src/features/network/application/wireguard_port.dart';
import 'package:switch_launcher/src/features/network/models/wireguard_state.dart';
import 'package:switch_launcher/src/shared/async/state_watch.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/command_runner.dart';

class LinuxWireGuard implements WireGuardPort {
  LinuxWireGuard(this._source, {CommandRunner? runner})
    : _run = runner ?? Process.run;

  final NetworkManagerSource _source;
  final CommandRunner _run;

  /// Reading a `.conf` is a feature of `nmcli`, not of the D-Bus interface.
  /// The keys stay in the file, out of the command line.
  static List<String> importArgv(String path) => [
    'nmcli',
    'connection',
    'import',
    'type',
    'wireguard',
    'file',
    path,
  ];

  @override
  Stream<WireGuardState> watch() => watchState(
    read: _read,
    changes: _source.changes,
    pollEvery: (_) => null,
    fallback: nmFallbackPollInterval,
    settle: const Duration(milliseconds: 100),
    name: 'LinuxWireGuard',
    logger: Log.network,
  );

  Future<WireGuardState> _read() async {
    try {
      return WireGuardReady(
        List.unmodifiable([
          for (final profile in await _profiles())
            WireGuardTunnel(
              id: profile.uuid,
              name: profile.id,
              link: profile.link,
            ),
        ]),
      );
    } on Object catch (e) {
      Log.network.warning('NetworkManager unreadable', e);
      return const WireGuardUnavailable();
    }
  }

  Future<List<NmProfile>> _profiles() async => [
    for (final profile in await _source.profiles(await _source.objects()))
      if (profile.type == 'wireguard') profile,
  ]..sort((a, b) => a.id.toLowerCase().compareTo(b.id.toLowerCase()));

  Future<NmProfile> _profile(String id) async =>
      (await _profiles()).where((profile) => profile.uuid == id).firstOrNull ??
      (throw const NetworkException('This tunnel no longer exists'));

  @override
  Future<void> connect(String id) =>
      nmGuard('Could not connect the tunnel', () async {
        final active = await _source.activate((await _profile(id)).path);
        if (await _source.succeeds(active)) return;
        throw const NetworkException('Could not connect the tunnel');
      });

  @override
  Future<void> disconnect(String id) =>
      nmGuard('Could not disconnect the tunnel', () async {
        if ((await _profile(id)).active case final active?) {
          await _source.deactivate(active);
        }
      });

  @override
  Future<void> importConfig(String path) =>
      nmGuard('Could not import this configuration', () async {
        final name = p.basenameWithoutExtension(path);
        // NetworkManager would keep both, impossible to tell apart.
        if ((await _profiles()).any((profile) => profile.id == name)) {
          throw const NetworkException('A tunnel already has this name');
        }
        // The file name becomes the name of a network interface.
        if (!_interfaceName.hasMatch(name)) {
          throw const NetworkException(
            'Rename the file: 15 characters at most, without spaces',
          );
        }
        await _run.checked(importArgv(path));
      });

  static final _interfaceName = RegExp(r'^[A-Za-z0-9_.=+-]{1,15}$');

  @override
  Future<void> forget(String id) => nmGuard(
    'Could not remove the tunnel',
    () async => _source.delete((await _profile(id)).path),
  );

  @override
  Future<void> dispose() => _source.close();
}
