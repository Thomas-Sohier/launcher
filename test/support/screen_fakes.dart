import 'dart:async';

import 'package:switch_launcher/src/features/idle/application/screen_power_port.dart';

class FakeScreenPower implements ScreenPowerPort {
  FakeScreenPower({this.supported = true});

  final bool supported;
  bool failOn = false;
  bool failOff = false;
  bool disposed = false;

  /// Every [setOn] asked, failed ones included.
  final calls = <(ScreenPanel, bool)>[];

  /// What the external screen was asked: it follows idle blanking alone.
  List<bool> get switches => [
    for (final (panel, on) in calls)
      if (panel == ScreenPanel.external) on,
  ];

  /// Holds the next switches back until completed.
  Completer<void>? hold;
  final _resumed = StreamController<void>.broadcast(sync: true);

  void resume() => _resumed.add(null);

  @override
  bool get isSupported => supported;

  @override
  Stream<void> get onResume => _resumed.stream;

  @override
  Future<void> setOn(ScreenPanel panel, {required bool on}) async {
    calls.add((panel, on));
    await hold?.future;
    if (on ? failOn : failOff) {
      throw const ScreenPowerException('gamescopectl failed');
    }
  }

  @override
  Future<void> dispose() async => disposed = true;
}
