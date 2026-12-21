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
// argv fixes (aucune valeur d'utilisateur), pas de shell. Lecture :
// `nmcli radio wifi` (« enabled » / « disabled ») et `rfkill list bluetooth`
// (lignes « Soft blocked » / « Hard blocked »).

import 'dart:io';

import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

typedef RadioProcessRunner =
    Future<ProcessResult> Function(String executable, List<String> arguments);

class LinuxConnectivity implements ConnectivityPort {
  LinuxConnectivity({RadioProcessRunner? runner})
    : _run = runner ?? Process.run;

  final RadioProcessRunner _run;

  static List<String> wifiSetArgv(bool on) => [
    'nmcli',
    'radio',
    'wifi',
    if (on) 'on' else 'off',
  ];
  static List<String> bluetoothSetArgv(bool on) => [
    'rfkill',
    if (on) 'unblock' else 'block',
    'bluetooth',
  ];
  static List<String> airplaneSetArgv(bool on) => [
    'rfkill',
    if (on) 'block' else 'unblock',
    'all',
  ];
  static const wifiGetArgv = ['nmcli', 'radio', 'wifi'];
  static const bluetoothGetArgv = ['rfkill', 'list', 'bluetooth'];

  @override
  Future<ConnectivityStatus> read() async {
    final results = await Future.wait([_wifi(), _bluetooth()]);
    return ConnectivityStatus(wifi: results[0], bluetooth: results[1]);
  }

  Future<bool?> _wifi() async {
    final out = await _output(wifiGetArgv);
    return switch (out?.trim()) {
      'enabled' => true,
      'disabled' => false,
      _ => null,
    };
  }

  Future<bool?> _bluetooth() async {
    final out = await _output(bluetoothGetArgv);
    if (out == null) return null;
    final soft = RegExp(r'Soft blocked:\s*(yes|no)').allMatches(out).toList();
    if (soft.isEmpty) return null;
    // On when no adapter is blocked, in software or in hardware.
    return !out.contains(RegExp(r'(Soft|Hard) blocked:\s*yes'));
  }

  /// Standard output, or null when the command cannot run or fails.
  Future<String?> _output(List<String> argv) async {
    try {
      final result = await _run(argv.first, argv.sublist(1));
      if (result.exitCode != 0) return null;
      return '${result.stdout}';
    } on ProcessException catch (error) {
      Log.quickMenu.fine('${argv.first} unavailable: ${error.message}');
      return null;
    }
  }

  @override
  Future<void> setWifi(bool on) =>
      _set(RadioKind.wifi, wifiSetArgv(on), 'Wi-Fi could not be switched');

  @override
  Future<void> setBluetooth(bool on) => _set(
    RadioKind.bluetooth,
    bluetoothSetArgv(on),
    'Bluetooth could not be switched',
  );

  @override
  Future<void> setAirplaneMode(bool on) => _set(
    RadioKind.airplane,
    airplaneSetArgv(on),
    'Airplane mode could not be switched',
  );

  Future<void> _set(RadioKind radio, List<String> argv, String message) async {
    Log.quickMenu.info('radio ${radio.name}: ${argv.join(' ')}');
    final ProcessResult result;
    try {
      result = await _run(argv.first, argv.sublist(1));
    } on ProcessException catch (error) {
      Log.quickMenu.warning(
        'radio ${radio.name}: cannot run ${argv.first}',
        error,
      );
      throw ConnectivityException(radio, message);
    }
    if (result.exitCode != 0) {
      Log.quickMenu.warning(
        'radio ${radio.name}: exit ${result.exitCode}: ${'${result.stderr}'.trim()}',
      );
      throw ConnectivityException(radio, message);
    }
  }
}
