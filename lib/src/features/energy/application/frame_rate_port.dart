// Contract: how many frames per second reach the screen. Listened to only
// while the "Optimise this game" assistant measures.

abstract interface class FrameRatePort {
  bool get isSupported;

  /// Frames per second, a figure every few seconds; the first ones may speak of
  /// what was on screen before. Ends with [FrameRateException] when the machine
  /// gives none. Cancelling the subscription stops the measure.
  Stream<double> watch();
}

class FrameRateException implements Exception {
  const FrameRateException(this.message);

  final String message;

  @override
  String toString() => message;
}

class UnsupportedFrameRate implements FrameRatePort {
  const UnsupportedFrameRate();

  @override
  bool get isSupported => false;

  @override
  Stream<double> watch() =>
      Stream.error(const FrameRateException('Not available without gamescope'));
}
