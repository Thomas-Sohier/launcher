// State of the shared on/off settings: one source for the quick menu and
// Settings, read back from the system after every write.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/providers/system_toggles_providers.dart';

@immutable
class SystemToggles {
  const SystemToggles({
    this.nightMode = const ToggleUnknown(),
    this.microphone = const ToggleUnknown(),
    this.hdr = const ToggleUnknown(),
  });

  final SystemToggleState nightMode;
  final SystemToggleState microphone;
  final SystemToggleState hdr;

  SystemToggleState operator [](SystemToggle toggle) => switch (toggle) {
    SystemToggle.nightMode => nightMode,
    SystemToggle.microphone => microphone,
    SystemToggle.hdr => hdr,
  };

  SystemToggles withState(SystemToggle toggle, SystemToggleState value) =>
      SystemToggles(
        nightMode: toggle == SystemToggle.nightMode ? value : nightMode,
        microphone: toggle == SystemToggle.microphone ? value : microphone,
        hdr: toggle == SystemToggle.hdr ? value : hdr,
      );

  @override
  bool operator ==(Object other) =>
      other is SystemToggles &&
      other.nightMode == nightMode &&
      other.microphone == microphone &&
      other.hdr == hdr;

  @override
  int get hashCode => Object.hash(nightMode, microphone, hdr);
}

class SystemTogglesNotifier extends Notifier<SystemToggles> {
  @override
  SystemToggles build() => const SystemToggles();

  SystemTogglesPort get _port => ref.read(systemTogglesPortProvider);

  /// Reads and writes run one after the other: two quick presses reach the
  /// system in order.
  Future<void> _queue = Future.value();

  /// Flips asked but not finished: a value read meanwhile is already old.
  final _pending = <SystemToggle, int>{};

  Future<void> _serialize(Future<void> Function() job) {
    final run = _queue.then((_) => job());
    _queue = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<void> _read(SystemTogglesPort port, SystemToggle toggle) async {
    final value = await port.read(toggle);
    if (!ref.mounted || (_pending[toggle] ?? 0) > 0) return;
    state = state.withState(toggle, value);
  }

  /// Reads every toggle again. Called when a screen showing them opens.
  Future<void> refresh() {
    final port = _port;
    return _serialize(() async {
      for (final toggle in SystemToggle.values) {
        await _read(port, toggle);
      }
    });
  }

  /// Flips [toggle]; does nothing while it is unknown or unavailable. Throws
  /// [SystemToggleException] once the state has been read back, for the caller
  /// to show the translated error.
  Future<void> flip(SystemToggle toggle) async {
    final current = state[toggle];
    if (current is! ToggleReady) return;
    final port = _port;
    final on = !current.on;
    state = state.withState(toggle, ToggleReady(on: on));
    _pending[toggle] = (_pending[toggle] ?? 0) + 1;
    await _serialize(() async {
      try {
        await port.write(toggle, on: on);
      } finally {
        _pending[toggle] = _pending[toggle]! - 1;
        await _read(port, toggle);
      }
    });
  }
}

final systemTogglesProvider =
    NotifierProvider<SystemTogglesNotifier, SystemToggles>(
      SystemTogglesNotifier.new,
    );
