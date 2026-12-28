// Shared D-Bus client hub, Riverpod-wrapped.
//
// Never opens a socket until a consumer actually requests a bus client.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_system_core/launcher_system_core.dart';

/// Shared lazy holder for system and session [DBusClient] instances.
final dbusHubProvider = Provider<DBusHub>((ref) {
  final hub = DBusHub();
  ref.onDispose(() => unawaited(hub.close()));
  return hub;
});
