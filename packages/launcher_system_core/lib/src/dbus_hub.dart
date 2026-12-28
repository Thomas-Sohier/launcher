// Lazy, shared, fault-tolerant holder for system and session D-Bus clients.
//
// Never opens a socket in its constructor; connection failures are caught and
// logged so callers can degrade gracefully when D-Bus is absent.

import 'package:dbus/dbus.dart';
import 'package:logging/logging.dart';

typedef DBusClientFactory = DBusClient Function();
typedef DBusServiceCheck =
    Future<bool> Function(DBusClient client, String name);

final _log = Logger('launcher_system_core.dbus_hub');

/// Holds lazily opened shared system and session [DBusClient] instances.
class DBusHub {
  DBusHub({
    DBusClientFactory? systemFactory,
    DBusClientFactory? sessionFactory,
    DBusServiceCheck? serviceCheck,
    Duration serviceCheckTimeout = const Duration(seconds: 2),
  }) : _systemFactory = systemFactory ?? DBusClient.system,
       _sessionFactory = sessionFactory ?? DBusClient.session,
       _serviceCheck = serviceCheck ?? _defaultServiceCheck,
       _serviceCheckTimeout = serviceCheckTimeout;

  final DBusClientFactory _systemFactory;
  final DBusClientFactory _sessionFactory;
  final DBusServiceCheck _serviceCheck;
  final Duration _serviceCheckTimeout;

  DBusClient? _system;
  bool _systemFailed = false;
  DBusClient? _session;
  bool _sessionFailed = false;

  static Future<bool> _defaultServiceCheck(DBusClient client, String name) =>
      client.nameHasOwner(name);

  /// Shared system bus client, or `null` if opening the connection failed.
  DBusClient? get system {
    if (_system != null) return _system;
    if (_systemFailed) return null;
    try {
      return _system = _systemFactory();
    } on Object catch (e) {
      _systemFailed = true;
      _log.warning('Could not open system D-Bus connection: $e');
      return null;
    }
  }

  /// Shared session bus client, or `null` if opening the connection failed.
  DBusClient? get session {
    if (_session != null) return _session;
    if (_sessionFailed) return null;
    try {
      return _session = _sessionFactory();
    } on Object catch (e) {
      _sessionFailed = true;
      _log.warning('Could not open session D-Bus connection: $e');
      return null;
    }
  }

  /// Whether [name] currently has an owner on the system (or [session]) bus.
  /// Returns `false` if the bus is unavailable or the query fails/times out.
  Future<bool> hasService(String name, {bool session = false}) async {
    final client = session ? this.session : system;
    if (client == null) return false;
    try {
      return await _serviceCheck(client, name).timeout(_serviceCheckTimeout);
    } on Object catch (e) {
      _log.fine(
        'D-Bus service check failed for $name '
        '(${session ? 'session' : 'system'}): $e',
      );
      return false;
    }
  }

  /// Closes any bus clients that were opened and clears cached failure state.
  Future<void> close() async {
    final opened = <DBusClient>[?_system, ?_session];
    _system = null;
    _session = null;
    _systemFailed = false;
    _sessionFailed = false;
    for (final client in opened) {
      try {
        await client.close();
      } on Object catch (e) {
        _log.warning('Error closing D-Bus client: $e');
      }
    }
  }
}
