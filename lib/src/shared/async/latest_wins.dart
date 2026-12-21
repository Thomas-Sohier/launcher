import 'dart:async';

/// Une écriture en vol au plus ; pendant ce temps seule la dernière valeur
/// demandée est gardée. Les appelants remplacés reçoivent le résultat de
/// l'écriture qui les remplace.
class LatestWins<T> {
  LatestWins(this._write);
  final Future<void> Function(T value) _write;
  bool _busy = false;
  ({T value})? _pending;
  Completer<void>? _pendingDone;

  Future<void> call(T value) {
    if (_busy) {
      _pending = (value: value);
      return (_pendingDone ??= Completer<void>()).future;
    }
    return _run(value);
  }

  Future<void> _run(T first) async {
    _busy = true;
    try {
      await _write(first);
    } finally {
      final next = _pending;
      final done = _pendingDone;
      _pending = null;
      _pendingDone = null;
      if (next == null) {
        _busy = false;
      } else {
        // Chaîne : la suivante part tout de suite, son résultat va à `done`.
        unawaited(
          _run(next.value).then(
            (_) => done?.complete(),
            onError: (Object e, StackTrace st) => done?.completeError(e, st),
          ),
        );
      }
    }
  }
}
