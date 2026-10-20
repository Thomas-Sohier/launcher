// UI state layer — Riverpod notifiers replacing the old ChangeNotifiers.
//
// Pure, synchronous view state: home-grid focus, settings-screen navigation,
// pause overlay selection and the transient toast. Each holds an immutable
// snapshot and exposes intent methods the shell/input router invoke; widgets
// watch the derived providers. No I/O, no Sway, no FFI here.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';

// --- Pause overlay ----------------------------------------------------------

final overlayProvider = NotifierProvider<OverlayNotifier, OverlayChoice?>(
  OverlayNotifier.new,
);

class OverlayNotifier extends Notifier<OverlayChoice?> {
  @override
  OverlayChoice? build() => null;

  void show([OverlayChoice choice = OverlayChoice.resume]) => state = choice;
  void hide() => state = null;

  void move(int delta) {
    const order = <OverlayChoice>[
      OverlayChoice.resume,
      OverlayChoice.home,
      OverlayChoice.quit,
      OverlayChoice.settings,
      OverlayChoice.power,
    ];
    final current = state ?? OverlayChoice.resume;
    final idx = (order.indexOf(current) + delta + order.length) % order.length;
    state = order[idx];
  }
}
