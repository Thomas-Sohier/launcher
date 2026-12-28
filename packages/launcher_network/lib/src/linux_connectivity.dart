// Radios Linux, sans root et sans D-Bus.
//
// - Wi-Fi : `nmcli radio wifi on|off`. NetworkManager autorise l'utilisateur
//   de la session locale active (polkit `network-control`), ce qui couvre la
//   session kiosque de Bazzite.
// - Bluetooth : `rfkill block|unblock bluetooth`. `/dev/rfkill` est ouvert à
//   l'utilisateur de la session par la règle uaccess de udev ; bluez rallume
//   l'adaptateur à la levée du blocage (`AutoEnable`).
// - Mode avion : `rfkill block|unblock all`, qui coupe aussi le Wi-Fi côté
//   noyau ; NetworkManager le voit comme `radio wifi` désactivée.
//
// argv fixes (aucune valeur d'utilisateur), pas de shell.
//
// Lecture : `/sys/class/rfkill/*`, sans lancer de commande ; le noyau y tient
// à jour les blocages logiciels et matériels, NetworkManager compris. Il émet
// un uevent à chaque changement : rien n'est sondé.

import 'dart:io';

import 'package:launcher_linux_ffi/netlink.dart';
import 'package:launcher_network/src/connectivity_port.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

final _log = Logger('connectivity');

/// Polling when uevents are unavailable, while the menu is open.
const connectivityFallbackPollInterval = Duration(seconds: 3);

class LinuxConnectivity implements ConnectivityPort {
  /// [root] replaces `/` and [changes] the kernel notifications, so tests
  /// read a fake tree.
  LinuxConnectivity({
    CommandRunner? runner,
    String root = '/',
    Stream<void> Function()? changes,
    ProgramProbe? probe,
  }) : _run = runner ?? Process.run,
       _root = root,
       _changes = changes ?? (() => KernelEvents.deviceChanges('rfkill')),
       _probe = probe ?? (runner == null ? ProgramProbe() : null);

  final CommandRunner _run;
  final String _root;
  final Stream<void> Function() _changes;
  final ProgramProbe? _probe;

  static List<String> wifiSetArgv({required bool on}) => [
    'nmcli',
    'radio',
    'wifi',
    if (on) 'on' else 'off',
  ];
  static List<String> bluetoothSetArgv({required bool on}) => [
    'rfkill',
    if (on) 'unblock' else 'block',
    'bluetooth',
  ];
  static List<String> airplaneSetArgv({required bool on}) => [
    'rfkill',
    if (on) 'block' else 'unblock',
    'all',
  ];

  @override
  Stream<ConnectivityStatus> watch() => watchState(
    read: read,
    changes: _changes(),
    pollEvery: (_) => null,
    fallback: connectivityFallbackPollInterval,
    settle: const Duration(milliseconds: 100),
    name: 'LinuxConnectivity',
    logger: _log,
  );

  @override
  Future<ConnectivityStatus> read() async {
    bool? wifi;
    bool? bluetooth;
    try {
      final switches = Directory(
        p.join(_root, 'sys', 'class', 'rfkill'),
      ).list();
      await for (final entry in switches) {
        final blocked = await _blocked(entry.path);
        if (blocked == null) continue;
        // A radio may have several switches (adapter, laptop key): it is on
        // when none of them blocks it.
        switch (await _read(p.join(entry.path, 'type'))) {
          case 'wlan':
            wifi = (wifi ?? true) && !blocked;
          case 'bluetooth':
            bluetooth = (bluetooth ?? true) && !blocked;
        }
      }
    } on FileSystemException catch (error) {
      _log.fine('rfkill unreadable: $error');
    }
    return ConnectivityStatus(wifi: wifi, bluetooth: bluetooth);
  }

  /// In software or in hardware; null when the switch cannot be read, such as
  /// one unplugged meanwhile.
  Future<bool?> _blocked(String path) async {
    final soft = await _read(p.join(path, 'soft'));
    final hard = await _read(p.join(path, 'hard'));
    if (soft == null || hard == null) return null;
    return soft == '1' || hard == '1';
  }

  Future<String?> _read(String path) async {
    try {
      return (await File(path).readAsString()).trim();
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<void> setWifi({required bool on}) =>
      _set(RadioKind.wifi, wifiSetArgv(on: on), 'Wi-Fi could not be switched');

  @override
  Future<void> setBluetooth({required bool on}) => _set(
    RadioKind.bluetooth,
    bluetoothSetArgv(on: on),
    'Bluetooth could not be switched',
  );

  @override
  Future<void> setAirplaneMode({required bool on}) => _set(
    RadioKind.airplane,
    airplaneSetArgv(on: on),
    'Airplane mode could not be switched',
  );

  Future<void> _set(RadioKind radio, List<String> argv, String message) async {
    final probe = _probe;
    if (probe != null && !await probe.has(argv.first)) {
      _log.warning('radio ${radio.name}: ${argv.first} is not installed');
      throw ConnectivityException(radio, message);
    }
    _log.info('radio ${radio.name}: ${argv.join(' ')}');
    try {
      await _run.checked(argv);
    } on CommandException catch (error) {
      _log.warning('radio ${radio.name}: failed', error);
      throw ConnectivityException(radio, message);
    }
  }
}
