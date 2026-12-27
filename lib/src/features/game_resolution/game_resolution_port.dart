// Contract: the size, in pixels, of the display Steam games draw on. The picture
// is enlarged to the screen by the compositor.

typedef PixelSize = ({int width, int height});

/// Shares of the screen offered, in percent of its width and height.
const gameRenderScales = [100, 75, 50];

/// [percent] of [screen], within the offered range, on even numbers.
PixelSize renderSize(PixelSize screen, int percent) {
  final share = percent.clamp(gameRenderScales.last, gameRenderScales.first);
  int side(int pixels) => (pixels * share / 200).round() * 2;
  return (width: side(screen.width), height: side(screen.height));
}

abstract interface class GameResolutionPort {
  bool get isSupported;

  /// Null: the size of the screen. Throws [GameResolutionException].
  Future<void> setSize(PixelSize? size);

  Future<void> dispose();
}

class GameResolutionException implements Exception {
  const GameResolutionException(this.message);

  final String message;

  @override
  String toString() => message;
}

class UnsupportedGameResolution implements GameResolutionPort {
  const UnsupportedGameResolution();

  @override
  bool get isSupported => false;

  @override
  Future<void> setSize(PixelSize? size) async =>
      throw const GameResolutionException('Not available without gamescope');

  @override
  Future<void> dispose() async {}
}
