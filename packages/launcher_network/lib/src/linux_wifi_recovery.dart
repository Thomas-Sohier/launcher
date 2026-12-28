// Wi-Fi recovery on Linux: NetworkManager tells when the link is lost, and a
// root service reloads the driver of the card.
//
// Seen on the Legion Go (MT7922, 25/12/2026): after a failed move to 6 GHz, the
// card answers no access point any more. Neither switching the radio off and on
// nor sleep brings it back; probing the driver again resets the card.
//
// The service is optional (`install.sh --wifi-recovery`): the launcher has no
// other right than starting it.

import 'dart:io';

import 'package:launcher_network/src/network_exception.dart';
import 'package:launcher_network/src/network_manager.dart';
import 'package:launcher_network/src/wifi_recovery_port.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:logging/logging.dart';

final _log = Logger('network');

const kWifiResetUnit = 'switch-launcher-wifi-reset.service';

class LinuxWifiRecovery implements WifiRecoveryPort {
  LinuxWifiRecovery(
    this._source, {
    CommandRunner? runner,
    Future<bool> Function()? isInstalled,
    bool ownsSource = true,
  }) : _run = runner ?? Process.run,
       _isInstalled =
           isInstalled ?? File('/etc/systemd/system/$kWifiResetUnit').exists,
       _ownsSource = ownsSource;

  final NetworkManagerSource _source;
  final CommandRunner _run;
  final Future<bool> Function() _isInstalled;
  final bool _ownsSource;

  @override
  Stream<WifiLinkChange> watch() => _source.deviceChanges
      .asyncMap(_read)
      .where((change) => change != null)
      .cast<WifiLinkChange>();

  Future<WifiLinkChange?> _read(NmDeviceChange change) async {
    final link = switch ((change.previous, change.state)) {
      (_, nmActivated) => WifiLinkChange.up,
      (nmActivated, nmFailed) => WifiLinkChange.lost,
      (_, nmUnmanaged || nmUnavailable || nmDeactivating) =>
        WifiLinkChange.ended,
      _ => null,
    };
    if (link == null) return null;
    try {
      // Tunnels and Ethernet change state too.
      final device = (await _source.objects())[change.path]?[nmDevice];
      return device?['DeviceType'] == nmWifiDevice ? link : null;
    } on Object catch (e) {
      _log.warning('NetworkManager unreadable', e);
      return null;
    }
  }

  @override
  Future<void> restart() async {
    if (!await _isInstalled()) {
      throw const NetworkException('The Wi-Fi recovery service is missing');
    }
    try {
      await _run.checked(const [
        'systemctl',
        'start',
        '--no-ask-password',
        kWifiResetUnit,
      ]);
    } on CommandException catch (e) {
      _log.warning('Wi-Fi driver not reloaded', e);
      throw const NetworkException('Could not restart the Wi-Fi');
    }
  }

  @override
  Future<void> dispose() => _ownsSource ? _source.close() : Future.value();
}
