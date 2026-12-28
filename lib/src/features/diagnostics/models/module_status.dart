// Availability status of an optional binary or D-Bus system module.

import 'package:flutter/foundation.dart';
import 'package:launcher_system_core/launcher_system_core.dart';

/// Reported availability of one optional system module.
@immutable
class ModuleStatus {
  const ModuleStatus({
    required this.id,
    required this.name,
    required this.availability,
  });

  /// Stable identifier (e.g. `bin:grim` or `dbus:org.bluez`).
  final String id;

  /// Technical name displayed as-is across locales.
  final String name;

  /// Structured availability result.
  final ModuleAvailability availability;

  @override
  bool operator ==(Object other) =>
      other is ModuleStatus &&
      other.id == id &&
      other.name == name &&
      other.availability == availability;

  @override
  int get hashCode => Object.hash(id, name, availability);

  @override
  String toString() => 'ModuleStatus($id: $availability)';
}
