// Proportions of the drawn battery of a wireless controller.

/// Factors of the glyph's size, then of the outline's own width and height.
abstract final class BatteryGlyphShape {
  /// Size of the drawing, as factors of the glyph size.
  static const width = 1.05;
  static const height = .55;

  /// Bolt beside it while charging, as a factor of the glyph size.
  static const bolt = .7;

  /// As factors of the drawing's height.
  static const stroke = .12;
  static const bodyRadius = .22;
  static const capTop = .3;
  static const capHeight = .4;
  static const chargeRadius = .1;

  /// The terminal, as a factor of the drawing's width.
  static const capWidth = .08;

  /// Room between the outline and the charge, in outline strokes.
  static const chargeInset = 1.2;

  /// Least charge drawn: a sliver stays visible on an empty battery.
  static const minCharge = .06;
}
