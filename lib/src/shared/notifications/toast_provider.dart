// UI state layer — the transient toast.
//
// One message owns the slot at a time, with the longevity of a Switch
// notification and no history. The severity is what tells the player whether
// the launcher refused something (error: red, broken icon) or merely said what
// it is doing (info: accent colour).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What a toast is telling the player.
enum ToastSeverity {
  /// A confirmation or a progress note.
  info,

  /// A refused action, a failed launch, a save that did not happen.
  error,
}

/// A message and how to read it.
@immutable
class Toast {
  const Toast(this.message, {this.severity = ToastSeverity.info});

  final String message;
  final ToastSeverity severity;

  bool get isError => severity == ToastSeverity.error;

  @override
  bool operator ==(Object other) =>
      other is Toast && message == other.message && severity == other.severity;

  @override
  int get hashCode => Object.hash(message, severity);
}

final toastProvider = NotifierProvider<ToastNotifier, Toast?>(
  ToastNotifier.new,
);

class ToastNotifier extends Notifier<Toast?> {
  ToastNotifier({this.duration = const Duration(seconds: 4)});

  /// How long a message stays up; injected so tests do not wait four seconds.
  final Duration duration;

  Timer? _timer;

  @override
  Toast? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  void show(String message, {ToastSeverity severity = ToastSeverity.info}) {
    final toast = Toast(message, severity: severity);
    _timer?.cancel();
    state = toast;
    _timer = Timer(duration, () {
      if (state == toast) state = null;
    });
  }

  void error(String message) => show(message, severity: ToastSeverity.error);

  void clear() {
    _timer?.cancel();
    state = null;
  }
}
