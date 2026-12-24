// Linux, dedicated gamescope session: the `drm_sleep_*_screen` convars of
// gamescope (3.17) set through `gamescopectl`, and logind's PrepareForSleep
// signal for the resume. Both are injected so tests run no process and open
// no bus.

import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:switch_launcher/src/features/idle/application/screen_power_port.dart';
import 'package:switch_launcher/src/shared/system/command_runner.dart';

/// One event each time the machine comes back from sleep.
abstract interface class ResumeSource {
  Stream<void> get resumed;

  Future<void> close();
}

class LinuxScreenPower implements ScreenPowerPort {
  LinuxScreenPower({CommandRunner? runner, ResumeSource? resume})
    : _run = runner ?? Process.run,
      _resume = resume ?? DBusResumeSource();

  final CommandRunner _run;
  final ResumeSource _resume;

  /// Fixed argv; `1` puts the screen to sleep.
  static List<String> argv(ScreenPanel panel, {required bool on}) => [
    'gamescopectl',
    'drm_sleep_${panel.name}_screen',
    if (on) '0' else '1',
  ];

  @override
  bool get isSupported => true;

  @override
  Stream<void> get onResume => _resume.resumed;

  @override
  Future<void> setOn(ScreenPanel panel, {required bool on}) async {
    try {
      await _run.checked(argv(panel, on: on));
    } on CommandException catch (e) {
      throw ScreenPowerException(e.message);
    }
  }

  @override
  Future<void> dispose() => _resume.close();
}

/// System bus `org.freedesktop.login1.Manager.PrepareForSleep(false)`.
class DBusResumeSource implements ResumeSource {
  DBusClient? _client;

  @override
  Stream<void> get resumed => DBusSignalStream(
    _client ??= DBusClient.system(),
    sender: 'org.freedesktop.login1',
    interface: 'org.freedesktop.login1.Manager',
    name: 'PrepareForSleep',
    path: DBusObjectPath('/org/freedesktop/login1'),
  ).where((signal) => signal.values.firstOrNull == const DBusBoolean(false));

  @override
  Future<void> close() async => _client?.close();
}
