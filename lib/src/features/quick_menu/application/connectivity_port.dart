// Contrat des radios du menu rapide : Wi-Fi, Bluetooth, mode avion.
// Intentions seulement : ni commande, ni binaire, ni code de sortie ne
// traverse la frontière. Implémentation Linux : `linux_connectivity.dart`,
// choix unique dans `providers/connectivity_providers.dart`.

import 'package:flutter/foundation.dart';

/// État des radios ; null = la radio n'existe pas ou n'est pas lisible.
@immutable
class ConnectivityStatus {
  const ConnectivityStatus({this.wifi, this.bluetooth});

  static const unavailable = ConnectivityStatus();

  final bool? wifi;
  final bool? bluetooth;

  /// Mode avion : toutes les radios connues sont coupées. Null sans radio.
  bool? get airplane {
    final radios = [?wifi, ?bluetooth];
    if (radios.isEmpty) return null;
    return radios.every((on) => !on);
  }

  ConnectivityStatus copyWith({bool? wifi, bool? bluetooth}) =>
      ConnectivityStatus(
        wifi: wifi ?? this.wifi,
        bluetooth: bluetooth ?? this.bluetooth,
      );

  @override
  bool operator ==(Object other) =>
      other is ConnectivityStatus &&
      other.wifi == wifi &&
      other.bluetooth == bluetooth;

  @override
  int get hashCode => Object.hash(wifi, bluetooth);
}

enum RadioKind { wifi, bluetooth, airplane }

/// Une radio qui n'a pas pu être changée. [message] est une phrase anglaise
/// fixe, traduite par `AppStrings.text` ; le détail technique est journalisé.
class ConnectivityException implements Exception {
  const ConnectivityException(this.radio, this.message);

  final RadioKind radio;
  final String message;

  @override
  String toString() => message;
}

abstract interface class ConnectivityPort {
  /// Ne lève jamais : une radio illisible est null.
  Future<ConnectivityStatus> read();

  /// The current state, then each change, whoever made it. Never fails.
  Stream<ConnectivityStatus> watch();

  /// Lèvent [ConnectivityException].
  Future<void> setWifi({required bool on});
  Future<void> setBluetooth({required bool on});

  /// Mode avion : coupe (ou rétablit) toutes les radios d'un coup.
  Future<void> setAirplaneMode({required bool on});
}

/// Plateformes sans backend : rien n'est lisible, tout échec est expliqué.
class UnsupportedConnectivity implements ConnectivityPort {
  const UnsupportedConnectivity();

  static const reason = 'Radio control is not available on this platform';

  @override
  Future<ConnectivityStatus> read() async => ConnectivityStatus.unavailable;

  @override
  Stream<ConnectivityStatus> watch() => const Stream.empty();

  @override
  Future<void> setWifi({required bool on}) async =>
      throw const ConnectivityException(RadioKind.wifi, reason);

  @override
  Future<void> setBluetooth({required bool on}) async =>
      throw const ConnectivityException(RadioKind.bluetooth, reason);

  @override
  Future<void> setAirplaneMode({required bool on}) async =>
      throw const ConnectivityException(RadioKind.airplane, reason);
}
