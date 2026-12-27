// What A and Y do in Settings › Connections. Failures become toasts.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/bluetooth/application/bluetooth_actions.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/network/application/network_exception.dart';
import 'package:switch_launcher/src/features/network/application/wifi_port.dart';
import 'package:switch_launcher/src/features/network/application/wireguard_config.dart';
import 'package:switch_launcher/src/features/network/application/wireguard_port.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/features/network/models/wireguard_state.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/settings/models/phone_import_state.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

final connectionActionsProvider = Provider<ConnectionActions>(
  ConnectionActions.new,
);

class ConnectionActions {
  ConnectionActions(this._ref);

  final Ref _ref;

  // WPA: 8 to 63 characters, or the key itself in 64 hexadecimal digits.
  static const _minPassword = 8;
  static const _maxPassword = 64;

  AppStrings get _strings => _ref.read(stringsProvider);
  ToastNotifier get _toasts => _ref.read(toastProvider.notifier);
  WifiPort get _wifi => _ref.read(wifiPortProvider);
  WireGuardPort get _wireGuard => _ref.read(wireGuardPortProvider);
  BluetoothActions get _bluetooth => _ref.read(bluetoothActionsProvider);

  /// Flips the switch of the [radio] row, or sets it to [on].
  Future<void> switchRadio(QuickRow radio, {bool? on}) async {
    try {
      await _ref.read(connectivityProvider.notifier).set(radio, on: on);
    } on ConnectivityException catch (e) {
      _toasts.error(_strings.text(e.message));
    }
  }

  /// A on [entry].
  Future<void> activate(ConnectionEntry entry) => switch (entry) {
    CommandEntry(:final command) => _command(command),
    WifiEntry(:final network) => toggleWifi(network),
    BluetoothEntry(:final device) => _bluetooth.activate(device),
    TunnelEntry(:final tunnel) => _toggleTunnel(tunnel),
  };

  Future<void> _command(ConnectionCommand command) => switch (command) {
    ConnectionCommand.turnOnWifi => switchRadio(QuickRow.wifi, on: true),
    ConnectionCommand.scanWifi => searchNetworks(),
    ConnectionCommand.turnOnBluetooth => _bluetooth.powerOn(),
    ConnectionCommand.scanBluetooth ||
    ConnectionCommand.stopBluetoothScan => _bluetooth.toggleScan(),
    ConnectionCommand.importTunnel => pickTunnelFile(),
    ConnectionCommand.importFromPhone => Future.sync(showPhoneCode),
  };

  Future<void> pickTunnelFile() =>
      _ref.read(filePanelProvider.notifier).open(FolderPicker.wireGuardConfig);

  void showPhoneCode() =>
      _ref.read(modalProvider.notifier).show(const PhoneImportState());

  Future<void> searchNetworks() {
    _toasts.show(_strings.text('Searching for networks…'));
    return _run(_wifi.scan);
  }

  /// A search nobody asked for, when the list opens: silent.
  Future<void> refreshNetworks() async {
    if (_ref.read(wifiStateProvider) is WifiReady) await _run(_wifi.scan);
  }

  /// Joins [network], or leaves it when it is in use.
  Future<void> toggleWifi(WifiNetwork network) async {
    final ssid = network.ssid;
    if (network.link != ConnectionLink.disconnected) {
      return _run(() => _wifi.disconnect(ssid));
    }
    String? password;
    if (!network.saved && network.security == WifiSecurity.password) {
      password = await _ref
          .read(textEntryProvider.notifier)
          .open(
            TextEntryRequest(
              title: _strings.wifiPassword(ssid),
              maxLength: _maxPassword,
            ),
          );
      if (password == null) return;
      if (password.length < _minPassword) {
        _toasts.error(
          _strings.text('A Wi-Fi password has 8 characters or more'),
        );
        return;
      }
    }
    await _run(
      () => _wifi.connect(ssid, password: password),
      done: _strings.connectedTo(ssid),
    );
  }

  /// The tunnel in use is cut before another one connects, as in the quick
  /// menu.
  Future<void> _toggleTunnel(WireGuardTunnel tunnel) => tunnel.isUp
      ? _run(() => _selectTunnel(null))
      : _run(
          () => _selectTunnel(tunnel.id),
          done: _strings.connectedTo(tunnel.name),
        );

  Future<void> _selectTunnel(String? id) =>
      _ref.read(wireGuardProvider.notifier).select(id);

  /// Leaves the tunnel at [position] alone up; 0 cuts them all.
  Future<void> selectTunnel(int position) async {
    final tunnels = _ref.read(wireGuardProvider).tunnels;
    final chosen = position == 0 ? null : tunnels.elementAtOrNull(position - 1);
    if (position != 0 && chosen == null) return;
    if (tunnels.indexWhere((tunnel) => tunnel.isUp) + 1 == position) return;
    await _run(
      () => _selectTunnel(chosen?.id),
      done: chosen == null
          ? _strings.text('Tunnel turned off')
          : _strings.connectedTo(chosen.name),
    );
  }

  /// Adds the tunnel of the file picked in the browser.
  Future<void> importTunnel(String path) => _run(
    () => _wireGuard.importConfig(path),
    done: _strings.text('Tunnel imported'),
  );

  /// Adds the tunnel received from a phone.
  Future<void> addTunnel(WireGuardConfig config) => _run(
    () => _wireGuard.addTunnel(config),
    done: _strings.text('Tunnel imported'),
  );

  Future<void> forgetNetwork(String ssid) =>
      _run(() => _wifi.forget(ssid), done: _strings.text('Network forgotten'));

  Future<void> setWifiBand(WifiNetwork network, WifiBand band) async {
    if (band == network.band) return;
    await _run(
      () => _wifi.setBand(network.ssid, band),
      done: _strings.wifiBandSet(network.ssid, band.label),
    );
  }

  Future<void> toggleWifiStays(WifiNetwork network) => _run(
    () => _wifi.setStays(network.ssid, stays: !network.stays),
    done: _strings.text(
      network.stays
          ? 'Free to change access point'
          : 'Staying on this access point',
    ),
  );

  Future<void> toggleWifiAutoConnect(WifiNetwork network) => _run(
    () => _wifi.setAutoConnect(network.ssid, on: !network.autoConnect),
    done: _strings.text(
      network.autoConnect
          ? 'This network is no longer joined by itself'
          : 'This network is joined by itself',
    ),
  );

  /// Joins the network in use once more, without cutting it first.
  Future<void> reconnectWifi(WifiNetwork network) => _run(
    () => _wifi.reconnect(network.ssid),
    done: _strings.connectedTo(network.ssid),
  );

  /// Settings › System › Diagnostics & rescue.
  Future<void> restartWifi() {
    _toasts.show(_strings.text('Restarting the Wi-Fi…'));
    return _run(
      _ref.read(wifiRecoveryPortProvider).restart,
      done: _strings.text('Wi-Fi restarted'),
    );
  }

  Future<void> forgetDevice(String address) => _bluetooth.forget(address);

  Future<void> forgetTunnel(String id) =>
      _run(() => _wireGuard.forget(id), done: _strings.text('Tunnel removed'));

  Future<void> _run(Future<void> Function() action, {String? done}) async {
    try {
      await action();
      if (done != null) _toasts.show(done);
    } on NetworkException catch (e) {
      _toasts.error(_strings.text(e.message));
    }
  }
}
