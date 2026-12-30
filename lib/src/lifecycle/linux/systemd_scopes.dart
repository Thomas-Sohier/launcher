// Scopes du gestionnaire systemd de l'utilisateur, par D-Bus.

import 'package:dbus/dbus.dart';
import 'package:switch_launcher/src/lifecycle/linux/app_cgroups.dart';

class SystemdScopes implements ScopeManager {
  const SystemdScopes();

  static const _timeout = Duration(seconds: 3);

  /// After a stop, before SIGKILL: a frozen application cannot answer.
  static const _stopTimeout = Duration(seconds: 5);

  @override
  Future<void> create(
    String unit,
    int pid, {
    String? boundTo,
    int? memoryHighBytes,
  }) => _call('StartTransientUnit', [
    DBusString(unit),
    const DBusString('fail'),
    DBusArray(DBusSignature('(sv)'), [
      _property('Description', const DBusString('Switch Launcher game')),
      _property('Slice', const DBusString('app.slice')),
      _property('PIDs', DBusArray.uint32([pid])),
      // Required by AttachProcessesToUnit.
      _property('Delegate', const DBusBoolean(true)),
      _property('CollectMode', const DBusString('inactive-or-failed')),
      _property('OOMPolicy', const DBusString('kill')),
      _property('TimeoutStopUSec', DBusUint64(_stopTimeout.inMicroseconds)),
      if (boundTo != null)
        for (final name in ['BindsTo', 'After'])
          _property(name, DBusArray.string([boundTo])),
      if (memoryHighBytes != null)
        _property('MemoryHigh', DBusUint64(memoryHighBytes)),
    ]),
    DBusArray(DBusSignature('(sa(sv))')),
  ], DBusSignature('o'));

  @override
  Future<void> attach(String unit, Set<int> pids) => _call(
    'AttachProcessesToUnit',
    [DBusString(unit), const DBusString(''), DBusArray.uint32(pids)],
    DBusSignature(''),
  );

  @override
  Future<void> stop(String unit) => _call('StopUnit', [
    DBusString(unit),
    const DBusString('replace'),
  ], DBusSignature('o'));

  static DBusStruct _property(String name, DBusValue value) =>
      DBusStruct([DBusString(name), DBusVariant(value)]);

  /// One connection per launch: nothing stays open while a game runs.
  Future<void> _call(
    String method,
    List<DBusValue> arguments,
    DBusSignature reply,
  ) async {
    final client = DBusClient.session();
    try {
      await client
          .callMethod(
            destination: 'org.freedesktop.systemd1',
            path: DBusObjectPath('/org/freedesktop/systemd1'),
            interface: 'org.freedesktop.systemd1.Manager',
            name: method,
            values: arguments,
            replySignature: reply,
          )
          .timeout(_timeout);
    } finally {
      await client.close();
    }
  }
}
