// Contract: leave the launcher's session for the host's desktop.
//
// On Bazzite the launcher replaces the client of the game mode session; the
// desktop (KDE Plasma) is another login session that steamos-manager switches
// to. The dock's Desktop button talks to this port only.

/// The switch failed; [message] is technical, the UI labels it.
class DesktopModeException implements Exception {
  const DesktopModeException(this.message);
  final String message;

  @override
  String toString() => message;
}

abstract interface class DesktopModePort {
  /// Whether this host can switch to a desktop session. Never throws.
  Future<bool> isAvailable();

  /// Ends the launcher's session and opens the desktop. Throws
  /// [DesktopModeException].
  Future<void> switchToDesktop();
}

/// Hosts without a session manager (Sway kiosk, Windows, tests): no Desktop
/// button.
class UnsupportedDesktopMode implements DesktopModePort {
  const UnsupportedDesktopMode();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<void> switchToDesktop() async =>
      throw const DesktopModeException('No desktop session on this system');
}
