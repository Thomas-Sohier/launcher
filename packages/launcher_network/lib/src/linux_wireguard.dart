// WireGuard tunnels through NetworkManager, which has them built in: no
// `wg-quick`, no root.

import 'dart:io';

import 'package:launcher_network/src/network_exception.dart';
import 'package:launcher_network/src/network_manager.dart';
import 'package:launcher_network/src/wireguard_config.dart';
import 'package:launcher_network/src/wireguard_port.dart';
import 'package:launcher_network/src/wireguard_state.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

final _log = Logger('network');

class LinuxWireGuard implements WireGuardPort {
  LinuxWireGuard(
    this._source, {
    CommandRunner? runner,
    Map<String, String>? environment,
    ProgramProbe? probe,
    bool ownsSource = true,
  }) : _run = runner ?? Process.run,
       _environment = environment ?? Platform.environment,
       _probe =
           probe ??
           (runner == null
               ? ProgramProbe(environment: environment ?? Platform.environment)
               : null),
       _ownsSource = ownsSource;

  final NetworkManagerSource _source;
  final CommandRunner _run;
  final Map<String, String> _environment;
  final ProgramProbe? _probe;
  final bool _ownsSource;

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
    logger: _log,
  );

  Future<WireGuardState> _read() async {
    try {
      return WireGuardReady(
        List.unmodifiable([
          for (final profile in await _profiles())
            WireGuardTunnel(
              id: profile.uuid,
              name: profile.id,
              address: nmAddresses(
                profile.settings['ipv4']?['address-data'],
              ).firstOrNull,
              link: profile.link,
            ),
        ]),
      );
    } on Object catch (e) {
      _log.warning('NetworkManager unreadable', e);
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
        final profiles = await _profiles();
        final target =
            profiles.where((profile) => profile.uuid == id).firstOrNull ??
            (throw const NetworkException('This tunnel no longer exists'));
        // Only the chosen tunnel may auto-connect after sleep/wake or reboot.
        for (final other in profiles) {
          if (other.uuid != id && other.autoConnects) {
            await _source.setAutoConnect(other.path, on: false);
          }
        }
        if (!target.autoConnects) {
          await _source.setAutoConnect(target.path, on: true);
        }
        final active = await _source.activate(target.path);
        if (await _source.succeeds(active)) return;
        throw const NetworkException('Could not connect the tunnel');
      });

  @override
  Future<void> disconnect(String id) =>
      nmGuard('Could not disconnect the tunnel', () async {
        final profile = await _profile(id);
        // Prevent NetworkManager from bringing this tunnel back up on wake.
        if (profile.autoConnects) {
          await _source.setAutoConnect(profile.path, on: false);
        }
        if (profile.active case final active?) {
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
        if (!isWireGuardName(name)) {
          throw const NetworkException(
            'Rename the file: 15 characters at most, without spaces',
          );
        }
        if (_probe != null && !await _probe.has('nmcli')) {
          _log.warning(
            'nmcli is not installed; cannot import WireGuard configuration',
          );
          throw const NetworkException('Could not import this configuration');
        }
        await _run.checked(importArgv(path));
        // `nmcli connection import` defaults to `autoconnect = yes`; turn it
        // off until the user explicitly connects this tunnel.
        final imported = (await _profiles())
            .where((profile) => profile.id == name)
            .firstOrNull;
        if (imported != null && imported.autoConnects) {
          await _source.setAutoConnect(imported.path, on: false);
        }
      });

  /// `nmcli` only reads files: this one lives in the session's own folder, in
  /// memory, for the time of the command.
  @override
  Future<void> addTunnel(WireGuardConfig config) =>
      nmGuard('Could not import this configuration', () async {
        final runtime = _environment['XDG_RUNTIME_DIR'];
        final parent = runtime == null || runtime.isEmpty
            ? Directory.systemTemp
            : Directory(runtime);
        final folder = await parent.createTemp('switch-launcher-wireguard-');
        try {
          // Dart creates it readable by all: closed before the keys go in.
          await _run.checked(['chmod', '700', folder.path]);
          final file = File(p.join(folder.path, '${config.name}.conf'));
          await file.writeAsString(config.text);
          await importConfig(file.path);
        } finally {
          await folder.delete(recursive: true);
        }
      });

  @override
  Future<void> forget(String id) => nmGuard(
    'Could not remove the tunnel',
    () async => _source.delete((await _profile(id)).path),
  );

  @override
  Future<void> dispose() => _ownsSource ? _source.close() : Future.value();
}
