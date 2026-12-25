// Restarts the Wi-Fi adapter by itself when a lost link does not come back.

import 'dart:async';

import 'package:switch_launcher/src/features/network/application/network_exception.dart';
import 'package:switch_launcher/src/features/network/application/wifi_recovery_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class WifiRecovery {
  WifiRecovery(this._port) {
    _subscription = _port.watch().listen(
      _onChange,
      onError: (Object e) => Log.network.warning('Wi-Fi link not watched', e),
    );
  }

  /// Left to the system to connect again. It has already tried for some 20 s
  /// before it reports the loss.
  static const grace = Duration(seconds: 10);

  final WifiRecoveryPort _port;
  late final StreamSubscription<WifiLinkChange> _subscription;
  Timer? _timer;

  /// Once per loss: out of range of the network, restarting changes nothing.
  bool _tried = false;

  void _onChange(WifiLinkChange change) {
    _timer?.cancel();
    switch (change) {
      case WifiLinkChange.up:
        _tried = false;
      case WifiLinkChange.lost:
        if (!_tried) _timer = Timer(grace, () => unawaited(_restart()));
      case WifiLinkChange.ended:
        break;
    }
  }

  Future<void> _restart() async {
    _tried = true;
    Log.network.info('Wi-Fi lost for good: restarting the adapter');
    try {
      await _port.restart();
      Log.network.info('Wi-Fi adapter restarted');
    } on NetworkException catch (e) {
      Log.network.warning('Wi-Fi adapter not restarted', e);
    }
  }

  void dispose() {
    _timer?.cancel();
    unawaited(_subscription.cancel());
  }
}
