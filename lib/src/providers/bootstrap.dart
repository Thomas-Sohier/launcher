// App bootstrap — sequences the async backend bring-up (§4 architecture):
//   config → input (evdev/FFI) → Sway IPC / lifecycle.
//
// The order matters: config must be loaded before input (which reads the Guide
// binding) and Sway (which reads the workspace/app-id settings). Each step is
// its own provider; this just awaits them in dependency order so the UI can
// gate on a single async value and show a splash until the backend is ready.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config_providers.dart';
import 'input_providers.dart';
import 'sway_providers.dart';

/// Completes once the whole backend is up. The root widget watches this to swap
/// the splash for the real UI. Fails only on a hard config/input error — Sway is
/// soft-failed inside [swayBootProvider], never here.
final bootstrapProvider = FutureProvider<void>((ref) async {
  await ref.watch(configProvider.future);
  await ref.watch(inputReadyProvider.future);
  await ref.watch(swayBootProvider.future);
});
