import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Cancellation shared by one ProviderScope's bootstrap attempt.
/// Registrations are invoked immediately when cancellation already happened.
class BootstrapCancellation {
  final _callbacks = <FutureOr<void> Function()>[];
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void register(FutureOr<void> Function() callback) {
    if (_cancelled) {
      unawaited(_invoke(callback));
    } else {
      _callbacks.add(callback);
    }
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final callback in List<FutureOr<void> Function()>.of(_callbacks)) {
      unawaited(_invoke(callback));
    }
    _callbacks.clear();
  }

  Future<void> _invoke(FutureOr<void> Function() callback) async {
    try {
      await callback();
    } catch (_) {
      // Cancellation is best effort; the bootstrap error remains the source
      // of truth and must not be replaced by a cleanup exception.
    }
  }

  void dispose() => _callbacks.clear();
}

final bootstrapCancellationProvider = Provider<BootstrapCancellation>((ref) {
  final cancellation = BootstrapCancellation();
  ref.onDispose(cancellation.dispose);
  return cancellation;
});
