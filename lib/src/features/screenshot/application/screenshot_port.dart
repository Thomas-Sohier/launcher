// Contract for taking a screenshot of the active display.
// Nothing above this layer knows about grim, gamescopectl, or file paths.

/// A screenshot could not be captured or saved.
class ScreenshotException implements Exception {
  const ScreenshotException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Captures a PNG screenshot to the user's screenshots directory.
abstract interface class ScreenshotPort {
  /// False when the platform has no screenshot backend.
  bool get isSupported;

  /// Takes a screenshot and returns the saved file name (basename only).
  /// Throws [ScreenshotException] on failure.
  Future<String> capture();
}

/// Inert backend for platforms without a screenshot implementation.
class UnsupportedScreenshot implements ScreenshotPort {
  const UnsupportedScreenshot();

  @override
  bool get isSupported => false;

  @override
  Future<String> capture() async =>
      throw const ScreenshotException('Screenshots are not supported here');
}
