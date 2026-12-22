// Input isolation ownership and Guide operation serialisation for
// [AppController]. Policy: [runSingleFlight] ignores a request made while an
// operation is in flight (held Guide button); [runAfterCurrent] queues it
// behind the operation instead of dropping it.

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
  Future<void>? _operation;

  bool get held => _held;
  int get generation => _generation;
  InputIsolationService? get service => _service;
  Future<void>? get operation => _operation;
  bool get busy => _operation != null;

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

  /// Runs [body] unless an operation is in flight; then waits for it and
  /// returns without running (duplicate press ignored).
  Future<void> runSingleFlight(Future<void> Function() body) async {
    final current = _operation;
    if (current != null) {
      Log.guide.info(
        'Guide request ignored: an operation is already in flight',
      );
      await _settle(current);
      return;
    }
    await _track(body());
  }

  /// Waits for any in-flight operation, then runs [body]. With [track] the
  /// body itself becomes the current operation.
  Future<void> runAfterCurrent(
    Future<void> Function() body, {
    bool track = true,
  }) async {
    await waitIdle();
    if (track) {
      await _track(body());
    } else {
      await body();
    }
  }

  Future<void> waitIdle() async {
    Future<void>? current;
    while ((current = _operation) != null) {
      await _settle(current!);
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

  Future<void> _settle(Future<void> f) async {
    try {
      await f;
    } on Object {
      // Seule la fin compte : l'échec revient à l'appelant de l'opération.
    }
  }
}
