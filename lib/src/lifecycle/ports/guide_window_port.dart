/// Native window boundary. It deliberately has no Flutter or GTK dependency.
abstract interface class GuideWindowPort {
  /// Whether a native overlay window is available to draw above the running
  /// application without bringing the launcher to the front.
  Future<bool> drawsAboveApplication();

  /// False when [show] fell back to drawing the menu in the launcher.
  bool get visible;

  Future<void> show();
  Future<void> hide();
}
