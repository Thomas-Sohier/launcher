// Input isolation ownership and overlay/Guide operation serialisation for
// [AppController].
//
// Serialisation policy:
// - [runSingleFlight]: ignores a request made while a Guide operation is in
//   flight (held Guide button), and claims the Guide slot before waiting for
//   any in-flight quick menu opening so the quick menu sees the takeover.
// - [runAfterCurrent]: queues behind any in-flight Guide operation. When
//   [track] is true, it also claims the slot before waiting for an in-flight
//   quick menu opening.
// - [trackQuickMenuOpening]: tracked separately from [_operation] so Guide
//   presses are not dropped as duplicates and closes/exits are not blocked.
// - [drainAll]: waits for in-flight Guide operations and any quick menu
//   opening (used on dispose).

import 'dart:async';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class GuideInputCoordinator {
  GuideInputCoordinator({
    required InputIsolationService? service,
    required Duration Function() timeout,
    required void Function(String detail) onReleaseError,
  }) : _service = service,
       _timeout = timeout,
       _onReleaseError = onReleaseError;

  final InputIsolationService? _service;
  final Duration Function() _timeout;

  /// A refused [acquire] is worded by its caller, which knows what failed.
  final void Function(String detail) _onReleaseError;

  bool _held = false;
  int _generation = 0;
  int _quickMenuGeneration = 0;
  bool _quickMenuCancelled = false;
  bool _guideTakeover = false;
  Future<void>? _operation;
  Future<bool>? _quickMenuOpening;

  bool get held => _held;
  InputIsolationService? get service => _service;
  bool get busy => _operation != null;
  bool get guideTakeover => _guideTakeover;

  Future<bool> acquire() async {
    final service = _service;
    if (service == null) return true;
    if (_held && service.isolationState == InputIsolationState.acquired) {
      return true;
    }
    late final InputIsolationResult result;
    final timer = Stopwatch()..start();
    try {
      result = await service.acquireIsolation(timeout: _timeout());
    } catch (error) {
      Log.input.warning('input isolation error: $error');
      return false;
    }
    if (!result.acquired) {
      Log.input.warning(
        'input isolation failed (${result.code.name}).'
        '${result.message == null ? '' : ' ${result.message}'}',
      );
      return false;
    }
    _held = true;
    _generation = result.generation;
    Log.input.info(
      'input isolation acquired (generation $_generation, ${timer.elapsedMilliseconds} ms)',
    );
    return true;
  }

  Future<bool> release() async {
    final service = _service;
    if (service == null || !_held) return true;
    final timer = Stopwatch()..start();
    final result = await service.releaseIsolation(
      timeout: _timeout(),
      generation: _generation,
    );
    if (!result.released) {
      _onReleaseError(
        'Input isolation remains active (${result.code.name}).'
        '${result.message == null ? '' : ' ${result.message}'}',
      );
      return false;
    }
    _held = false;
    _generation = result.generation;
    Log.input.info(
      'input isolation released (generation $_generation, ${timer.elapsedMilliseconds} ms)',
    );
    return true;
  }

  /// Runs [body] unless a Guide operation is in flight; then waits for it and
  /// returns without running (duplicate press ignored). Claims the Guide slot
  /// before awaiting any in-flight quick menu opening so the quick menu sees
  /// the takeover.
  Future<void> runSingleFlight(Future<void> Function() body) async {
    final current = _operation;
    if (current != null) {
      Log.guide.info(
        'Guide request ignored: an operation is already in flight',
      );
      await _settle(current);
      return;
    }
    _guideTakeover = true;
    try {
      await _track(_runAfterQuickMenu(body));
    } finally {
      _guideTakeover = false;
    }
  }

  /// Waits for any in-flight Guide operation, then runs [body]. With [track]
  /// the body itself becomes the current Guide operation and waits for any
  /// in-flight quick menu opening after claiming the slot. When [takeover] is
  /// false (e.g. closing the quick menu), an in-flight quick menu opening is
  /// not told that the Guide took over its grab.
  Future<void> runAfterCurrent(
    Future<void> Function() body, {
    bool track = true,
    bool takeover = true,
  }) async {
    await waitIdle();
    if (track) {
      final previous = _guideTakeover;
      if (takeover) _guideTakeover = true;
      try {
        await _track(_runAfterQuickMenu(body));
      } finally {
        _guideTakeover = previous;
      }
    } else {
      await body();
    }
  }

  /// Tracks a quick menu opening separately from [_operation] so Guide presses
  /// wait and take over instead of being dropped, and closes/exits do not wait.
  Future<bool> trackQuickMenuOpening(
    Future<bool> Function(bool Function() isCancelled) body,
  ) async {
    if (_quickMenuOpening != null) return false;
    final gen = ++_quickMenuGeneration;
    _quickMenuCancelled = false;
    bool isCancelled() => _quickMenuCancelled || gen != _quickMenuGeneration;
    final opening = body(isCancelled);
    _quickMenuOpening = opening;
    try {
      return await opening;
    } finally {
      if (identical(_quickMenuOpening, opening)) _quickMenuOpening = null;
    }
  }

  /// Marks any in-flight quick menu opening as cancelled so it cleans up its
  /// grab and window instead of opening once its pending acquire/show settles.
  void cancelQuickMenuOpening() {
    if (_quickMenuOpening != null) {
      _quickMenuCancelled = true;
    }
  }

  Future<void> waitIdle() async {
    Future<void>? current;
    while ((current = _operation) != null) {
      await _settle(current!);
    }
  }

  /// Waits for any in-flight Guide operations and any quick menu opening,
  /// logging failures instead of rethrowing.
  Future<void> drainAll() async {
    Future<void>? current;
    while ((current = _operation) != null) {
      await _settle(
        current!,
        errorPrefix: 'Guide operation failed while disposing',
      );
    }
    await _settleQuickMenu();
  }

  Future<void> _runAfterQuickMenu(Future<void> Function() body) async {
    if (_quickMenuOpening != null) {
      await _settleQuickMenu();
    }
    await body();
  }

  Future<void> _settleQuickMenu() async {
    final opening = _quickMenuOpening;
    if (opening != null) {
      await _settle(
        opening,
        errorPrefix: 'quick menu opening failed',
        logger: Log.quickMenu.warning,
      );
    }
  }

  Future<void> _track(Future<void> operation) async {
    _operation = operation;
    try {
      await operation;
    } finally {
      if (identical(_operation, operation)) _operation = null;
    }
  }

  Future<void> _settle(
    Future<Object?> future, {
    String? errorPrefix,
    void Function(Object message)? logger,
  }) async {
    try {
      await future;
    } on Object catch (error) {
      if (errorPrefix != null) {
        (logger ?? Log.lifecycle.warning)('$errorPrefix: $error');
      }
      // Seule la fin compte : l'échec revient à l'appelant de l'opération.
    }
  }
}
