// D-Bus values as plain Dart ones, for the services that describe themselves
// with an ObjectManager (BlueZ, NetworkManager). Kept apart so their sources
// hand maps to the backends, and tests need no D-Bus type.

import 'package:dbus/dbus.dart';

/// Properties by name, by interface.
typedef DBusInterfaces = Map<String, Map<String, Object?>>;

/// [DBusInterfaces] by object path.
typedef DBusObjects = Map<String, DBusInterfaces>;

DBusObjects decodeDBusObjects(
  Map<DBusObjectPath, Map<String, Map<String, DBusValue>>> raw,
) => {
  for (final MapEntry(:key, :value) in raw.entries)
    key.value: {
      for (final interface in value.entries)
        interface.key: decodeDBusProperties(interface.value),
    },
};

/// An `a{sa{sv}}` value.
DBusInterfaces decodeDBusInterfaces(DBusValue raw) => {
  for (final MapEntry(:key, :value) in raw.asDict().entries)
    key.asString(): decodeDBusProperties(value.asStringVariantDict()),
};

Map<String, Object?> decodeDBusProperties(Map<String, DBusValue> raw) => {
  for (final MapEntry(:key, :value) in raw.entries) key: decodeDBusValue(value),
};

/// Object paths become strings, and every integer an [int].
Object? decodeDBusValue(DBusValue value) => switch (value) {
  DBusVariant(:final value) => decodeDBusValue(value),
  DBusObjectPath(:final value) => value,
  DBusBoolean(:final value) => value,
  DBusByte(:final value) => value,
  DBusInt16(:final value) => value,
  DBusUint16(:final value) => value,
  DBusInt32(:final value) => value,
  DBusUint32(:final value) => value,
  DBusInt64(:final value) => value,
  DBusUint64(:final value) => value,
  DBusDouble(:final value) => value,
  DBusString(:final value) => value,
  DBusArray(:final children) =>
    children.map(decodeDBusValue).toList(growable: false),
  _ => value.toNative(),
};
