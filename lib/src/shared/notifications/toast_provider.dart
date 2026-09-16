// UI state layer — Riverpod notifiers replacing the old ChangeNotifiers.
//
// Pure, synchronous view state: home-grid focus, settings-screen navigation,
// pause overlay selection and the transient toast. Each holds an immutable
// snapshot and exposes intent methods the shell/input router invoke; widgets
// watch the derived providers. No I/O, no Sway, no FFI here.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

// --- Transient toast --------------------------------------------------------

final toastProvider = NotifierProvider<ToastNotifier, String?>(
  ToastNotifier.new,
);

class ToastNotifier extends Notifier<String?> {
  Timer? _timer;

  @override
  String? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  void show(String message) {
    _timer?.cancel();
    state = message;
    _timer = Timer(const Duration(seconds: 4), () {
      if (state == message) state = null;
    });
  }

  void clear() {
    _timer?.cancel();
    state = null;
  }
}
