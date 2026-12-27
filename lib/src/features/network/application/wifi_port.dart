// Contract of the Wi-Fi networks: which are in range, and joining one. The
// radio itself is switched by `ConnectivityPort`, like the other radios.
//
// Platform implementations live next to this file and are selected in
// `providers/network_providers.dart`.

import 'package:switch_launcher/src/features/network/application/network_exception.dart';
import 'package:switch_launcher/src/features/network/models/wifi_details.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';

/// Every action throws [NetworkException].
abstract interface class WifiPort {
  /// The current state when listened to, then each change, whoever made it.
  Stream<WifiState> watch();

  /// What there is to tell about [ssid], then each change.
  Stream<WifiDetails> watchDetails(String ssid);

  /// Looks for networks; they arrive through [watch].
  Future<void> scan();

  /// Joins [ssid] and waits for the outcome. A network that is not saved is
  /// saved, unless it could not be joined; [password] only serves then.
  Future<void> connect(String ssid, {String? password});

  Future<void> disconnect(String ssid);

  /// Drops the saved connection and its password.
  Future<void> forget(String ssid);

  /// Keeps the saved network [ssid] on [band]. In use, it is joined again at
  /// once; if that fails, the previous band is put back.
  /// A network kept on its access point is then kept on the one joined there.
  Future<void> setBand(String ssid, WifiBand band);

  /// Keeps the saved network [ssid] on the access point in use, or lets the
  /// machine change it again. In use, it is joined again at once; if that
  /// fails, the previous choice is put back.
  Future<void> setStays(String ssid, {required bool stays});

  /// Whether the machine joins the saved network [ssid] by itself. The current
  /// connection is left alone.
  Future<void> setAutoConnect(String ssid, {required bool on});

  /// Joins the network [ssid], in use, once more.
  Future<void> reconnect(String ssid);

  Future<void> dispose();
}

/// Platforms without a backend.
class UnsupportedWifi implements WifiPort {
  const UnsupportedWifi();

  static const _unavailable = NetworkException(
    'Wi-Fi networks cannot be managed on this machine',
  );

  @override
  Stream<WifiState> watch() => Stream.value(const WifiUnavailable());

  @override
  Stream<WifiDetails> watchDetails(String ssid) =>
      Stream.value(const WifiDetails());

  @override
  Future<void> scan() async => throw _unavailable;

  @override
  Future<void> connect(String ssid, {String? password}) async =>
      throw _unavailable;

  @override
  Future<void> disconnect(String ssid) async => throw _unavailable;

  @override
  Future<void> forget(String ssid) async => throw _unavailable;

  @override
  Future<void> setBand(String ssid, WifiBand band) async => throw _unavailable;

  @override
  Future<void> setStays(String ssid, {required bool stays}) async =>
      throw _unavailable;

  @override
  Future<void> setAutoConnect(String ssid, {required bool on}) async =>
      throw _unavailable;

  @override
  Future<void> reconnect(String ssid) async => throw _unavailable;

  @override
  Future<void> dispose() async {}
}
