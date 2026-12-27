// On/off settings of the machine that the quick menu and Settings share: night
// mode, microphone, HDR. Intentions only: no atom, command nor file crosses
// this boundary. One implementation per platform, chosen in
// `providers/system_toggles_providers.dart`.

import 'package:flutter/foundation.dart';

enum SystemToggle { nightMode, microphone, hdr }

/// What is known of a toggle. Never an invented value: a toggle the machine
/// cannot drive is [ToggleUnavailable] and its row is dimmed with the reason.
@immutable
sealed class SystemToggleState {
  const SystemToggleState();
}

/// Not read yet.
final class ToggleUnknown extends SystemToggleState {
  const ToggleUnknown();
}

/// Nothing on this machine can drive it.
final class ToggleUnavailable extends SystemToggleState {
  const ToggleUnavailable();
}

/// Read back from the system. For [SystemToggle.microphone], on = not muted.
final class ToggleReady extends SystemToggleState {
  const ToggleReady({required this.on});

  final bool on;

  @override
  bool operator ==(Object other) => other is ToggleReady && other.on == on;

  @override
  int get hashCode => on.hashCode;
}

class SystemToggleException implements Exception {
  const SystemToggleException(this.toggle, this.message);

  final SystemToggle toggle;
  final String message;

  @override
  String toString() => message;
}

abstract interface class SystemTogglesPort {
  /// Never throws: a toggle that cannot be read is [ToggleUnavailable].
  Future<SystemToggleState> read(SystemToggle toggle);

  /// Throws [SystemToggleException] when the system refuses.
  Future<void> write(SystemToggle toggle, {required bool on});
}

/// Fallback: every row is dimmed, every write fails with a typed error.
class UnsupportedSystemToggles implements SystemTogglesPort {
  const UnsupportedSystemToggles();

  @override
  Future<SystemToggleState> read(SystemToggle toggle) async =>
      const ToggleUnavailable();

  @override
  Future<void> write(SystemToggle toggle, {required bool on}) async =>
      throw SystemToggleException(toggle, 'Not available on this machine');
}
