// Contract of a Wi-Fi adapter that stops answering: knowing the link was lost,
// and starting the adapter again. Selected in `providers/network_providers.dart`.

import 'package:switch_launcher/src/features/network/application/network_exception.dart';

enum WifiLinkChange {
  /// Connected.
  up,

  /// Lost without anyone asking for it.
  lost,

  /// Ended on purpose: disconnected, switched off, or the machine sleeps.
  ended,
}

abstract interface class WifiRecoveryPort {
  Stream<WifiLinkChange> watch();

  /// Starts the adapter again from scratch, which cuts the Wi-Fi for a few
  /// seconds. Throws [NetworkException].
  Future<void> restart();

  Future<void> dispose();
}

/// Platforms without a backend.
class UnsupportedWifiRecovery implements WifiRecoveryPort {
  const UnsupportedWifiRecovery();

  @override
  Stream<WifiLinkChange> watch() => const Stream.empty();

  @override
  Future<void> restart() async => throw const NetworkException(
    'The Wi-Fi cannot be restarted on this machine',
  );

  @override
  Future<void> dispose() async {}
}
