// Input service layer, Riverpod-wrapped (Annexe B).
//
// [inputServiceProvider] injects the isolate-backed evdev facade; everything
// above depends only on the derived streams below, never on FFI. Bindings are
// seeded once from config at [inputReadyProvider] boot; later re-learns are
// pushed live via [InputService.setBindings] (the shell does that) rather than
// restarting the isolate — so this layer deliberately reads config bindings
// non-reactively.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../input/binding.dart';
import '../input/gamepad.dart';
import '../input/input_service.dart';
import 'config_providers.dart';

/// The evdev input facade. Created eagerly; started by [inputReadyProvider].
final inputServiceProvider = Provider<InputService>((ref) {
  final service = InputService();
  ref.onDispose(service.dispose);
  return service;
});

/// Bindings decoded from config: the Guide gesture plus keyboard fallbacks.
List<Binding> _bindingsFor(Ref ref) {
  final settings = ref.read(settingsProvider);
  return <Binding>[
    Binding.decode(settings.guideBinding),
    for (final b in settings.fallbackBindings) Binding.decode(b),
  ];
}

/// Boots the input isolate and waits until it is ready. Awaited by the app
/// bootstrap. Works without Sway/gamepad — the UI stays navigable.
final inputReadyProvider = FutureProvider<void>((ref) async {
  final service = ref.watch(inputServiceProvider);
  await service.start(_bindingsFor(ref));
});

/// Device-set changes (hotplug / rescan). The only input stream exposed as a
/// provider — the shell subscribes to the rest of the service's streams
/// directly, since their events (navigation edges, void activity pulses) don't
/// map cleanly onto AsyncValue's dedup semantics.
final inputDevicesProvider = StreamProvider<List<InputDeviceInfo>>((ref) {
  return ref.watch(inputServiceProvider).onDevices;
});

/// Live count of connected gamepads (drives the settings screen).
final gamepadCountProvider = Provider<int>((ref) {
  final devices = ref.watch(inputDevicesProvider).value ?? const [];
  return devices.where((d) => d.isGamepad).length;
});
