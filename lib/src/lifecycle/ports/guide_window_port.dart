/// Native window boundary. It deliberately has no Flutter or GTK dependency.
abstract interface class GuideWindowPort {
  Future<void> show();
  Future<void> hide();
}
