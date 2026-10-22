/// System actions offered by the dock's Power button, in display order.
///
/// Closing the menu is not an entry: B/Back cancels, like the console menu.
enum PowerAction {
  sleep,
  restart,
  powerOff;

  /// Destructive actions ask before running: the launcher goes down with the
  /// machine. Sleeping is the console's own behaviour and runs on A.
  bool get needsConfirmation =>
      this == PowerAction.restart || this == PowerAction.powerOff;
}
