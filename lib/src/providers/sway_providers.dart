// Sway IPC + lifecycle layer, Riverpod-wrapped (§6).
//
// Boots the command/event IPC connections and the [AppController] that owns the
// launch→pause→close FSM. Fails soft: if Sway is unavailable the controller is
// null and a warning is surfaced, so the menu stays navigable (launching is
// just disabled) — the launcher runs under a supervisor that would otherwise
// restart-loop on a hard crash.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../lifecycle/app_controller.dart';
import '../sway/sway_ipc.dart';
import 'config_providers.dart';

/// Result of attempting to bring up Sway IPC: either a live controller or a
/// human-readable reason it is unavailable (never both meaningfully set).
class SwayBoot {
  const SwayBoot({this.controller, this.warning});
  final AppController? controller;
  final String? warning;
}

/// Connects to Sway and builds the lifecycle controller, recovering any app a
/// previous session left paused (§6.13). Soft-fails to a warning.
final swayBootProvider = FutureProvider<SwayBoot>((ref) async {
  try {
    final cmd = await SwayCommandClient.connect();
    final evt = await SwayEventClient.subscribe(['window']);
    final controller = AppController(
      sway: cmd,
      events: evt,
      settings: ref.read(settingsProvider),
    );
    ref.onDispose(controller.dispose);
    await controller.recoverOrphans();
    return SwayBoot(controller: controller);
  } catch (e) {
    return SwayBoot(
      warning: 'Sway IPC unavailable: $e\n'
          'Launching apps is disabled; the menu is still navigable.',
    );
  }
});

/// The lifecycle controller, or null when Sway IPC is unavailable. Callers must
/// handle null (e.g. show a toast instead of launching). Its signal/state/error
/// streams are consumed directly by the shell controller.
final appControllerProvider = Provider<AppController?>((ref) {
  return ref.watch(swayBootProvider).value?.controller;
});

/// A one-time warning to surface if Sway could not be reached at boot.
final swayWarningProvider = Provider<String?>((ref) {
  return ref.watch(swayBootProvider).value?.warning;
});
