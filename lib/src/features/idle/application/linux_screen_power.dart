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
  static List<List<String>> argv({required bool on}) => [
    for (final screen in const ['internal', 'external'])
      ['gamescopectl', 'drm_sleep_${screen}_screen', if (on) '0' else '1'],
  ];

  /// Fixed argv for toggling only the internal screen.
  static List<String> internalArgv({required bool on}) => [
    'gamescopectl',
    'drm_sleep_internal_screen',
    if (on) '0' else '1',
  ];

  @override
  bool get isSupported => true;

  @override
  Stream<void> get onResume => _resume.resumed;

  /// Both screens are asked even when the first one fails: switching on must
  /// not leave the other one dark.
  @override
  Future<void> setOn({required bool on}) async {
    CommandException? failure;
    for (final command in argv(on: on)) {
      try {
        await _run.checked(command);
      } on CommandException catch (e) {
        failure ??= e;
      }
    }
    if (failure != null) throw ScreenPowerException(failure.message);
  }

  @override
  Future<void> setInternalOn(bool on) async {
    try {
      await _run.checked(internalArgv(on: on));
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
