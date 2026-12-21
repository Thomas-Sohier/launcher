// Contract: keep the screen awake while the launcher is being used through a
// path the desktop cannot see.
//
// InputPlumber in intercept mode sends the controller to the launcher over
// D-Bus only, and desktops never count a gamepad as user activity anyway: under
// KDE the screen dimmed after a minute while the user was navigating. The
// shell reports every input here; the backend decides how the host is told.

/// One capability: "the user is active right now".
abstract interface class ScreenIdlePort {
  /// The user just pressed something. Cheap, may be called on every event.
  void reportActivity();

  /// Gives back anything held (an idle inhibition).
  Future<void> dispose();
}

/// Hosts without an idle manager to talk to (gamescope session, tests):
/// nothing to keep awake.
class UnsupportedScreenIdle implements ScreenIdlePort {
  const UnsupportedScreenIdle();

  @override
  void reportActivity() {}

  @override
  Future<void> dispose() async {}
}
