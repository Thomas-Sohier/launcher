import 'dart:async';

import 'package:switch_launcher/src/features/idle/application/screen_power_port.dart';

class FakeScreenPower implements ScreenPowerPort {
  FakeScreenPower({this.supported = true});

  final bool supported;
  bool failOn = false;
  bool failOff = false;
  bool disposed = false;

  /// Every [setOn] asked, failed ones included.
  final switches = <bool>[];
  final _resumed = StreamController<void>.broadcast(sync: true);

  void resume() => _resumed.add(null);

  @override
  bool get isSupported => supported;

  @override
  Stream<void> get onResume => _resumed.stream;

  @override
  Future<void> setOn({required bool on}) async {
    switches.add(on);
    if (on ? failOn : failOff) {
      throw const ScreenPowerException('gamescopectl failed');
    }
  }

  @override
  Future<void> setInternalOn(bool on) => setOn(on: on);

  @override
  Future<void> dispose() async => disposed = true;
}
