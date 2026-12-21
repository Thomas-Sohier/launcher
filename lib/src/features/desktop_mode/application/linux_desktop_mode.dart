// Linux: steamos-manager's SessionManagement1 (session bus), as used by
// Bazzite's "Switch to Desktop". The D-Bus side is a [SessionManagerSource]
// so tests never open a bus.

import 'package:dbus/dbus.dart';
import 'package:switch_launcher/src/features/desktop_mode/application/desktop_mode_port.dart';

abstract interface class SessionManagerSource {
  /// True when steamos-manager answers with its session interface.
  Future<bool> hasSessionManagement();

  Future<void> switchToDesktopMode();
}

class LinuxDesktopMode implements DesktopModePort {
  LinuxDesktopMode({SessionManagerSource? source})
    : _source = source ?? DBusSessionManager();

  final SessionManagerSource _source;

  @override
  Future<bool> isAvailable() async {
    try {
      return await _source.hasSessionManagement();
    } on Object {
      return false;
    }
  }

  @override
  Future<void> switchToDesktop() async {
    try {
      await _source.switchToDesktopMode();
    } on DesktopModeException {
      rethrow;
    } on Object catch (error) {
      throw DesktopModeException('$error');
    }
  }
}

class DBusSessionManager implements SessionManagerSource {
  static const _name = 'com.steampowered.SteamOSManager1';
  static const _interface =
      'com.steampowered.SteamOSManager1.SessionManagement1';

  Future<T> _withObject<T>(Future<T> Function(DBusRemoteObject) body) async {
    final client = DBusClient.session();
    try {
      return await body(
        DBusRemoteObject(
          client,
          name: _name,
          path: DBusObjectPath('/com/steampowered/SteamOSManager1'),
        ),
      );
    } finally {
      await client.close();
    }
  }

  @override
  Future<bool> hasSessionManagement() => _withObject((object) async {
    final xml = await object.introspect();
    return xml.interfaces.any((i) => i.name == _interface);
  });

  @override
  Future<void> switchToDesktopMode() => _withObject(
    (object) => object.callMethod(
      _interface,
      'SwitchToDesktopMode',
      const [],
      replySignature: DBusSignature(''),
    ),
  );
}
