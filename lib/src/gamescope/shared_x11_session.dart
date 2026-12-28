// Lazy holder for a single [X11Session] shared across multiple consumers.
//
// Avoids spawning duplicate X11 worker isolates for root-window readers/writers
// such as display performance settings and system toggles. Failed open attempts
// are not cached so subsequent calls retry.

import 'package:launcher_gamescope/launcher_gamescope.dart';

class SharedX11Session {
  SharedX11Session(this._open);

  final Future<X11Session> Function() _open;
  Future<X11Session>? _session;

  /// Opens the session on first use, or returns the in-flight / active one.
  Future<X11Session> open() =>
      _session ??= _open().catchError((Object e, StackTrace s) {
        _session = null;
        Error.throwWithStackTrace(e, s);
      });

  /// Closes the session if one was opened. Safe to call multiple times or
  /// without ever calling [open].
  Future<void> close() async {
    final pending = _session;
    _session = null;
    if (pending == null) return;
    final X11Session session;
    try {
      session = await pending;
    } on Object {
      // Failed open attempts already threw to their callers; nothing to close.
      return;
    }
    await session.close();
  }
}
