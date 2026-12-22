/// Native window boundary. It deliberately has no Flutter or GTK dependency.
abstract interface class GuideWindowPort {
  /// Whether the window is drawn above an application that keeps the screen,
  /// and only then: the menu must not bring the launcher to the front.
  Future<bool> drawsAboveApplication();

  /// False when [show] fell back to drawing the menu in the launcher.
  bool get visible;

  Future<void> show();
  Future<void> hide();
}
