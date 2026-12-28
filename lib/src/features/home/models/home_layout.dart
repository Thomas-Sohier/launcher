import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/config/config_model.dart';

/// What the home screen layout reads from [Settings], status bar apart.
@immutable
class HomeLayout {
  const HomeLayout({
    this.background,
    this.cornerRadiusFraction = 0.012,
    this.overscanSafeAreaFraction = 0.05,
    this.tileAspectRatio = 1.0,
    this.uiScale = 1.0,
    this.gridColumns = HomeSettings.defaultGridColumns,
    this.wallpaperDim = 0.0,
    this.wallpaperBlur = 0.0,
  });

  factory HomeLayout.fromSettings(Settings s) => HomeLayout(
    background: s.home.background,
    cornerRadiusFraction: s.home.cornerRadiusFraction,
    overscanSafeAreaFraction: s.home.overscanSafeAreaFraction,
    tileAspectRatio: s.home.tileAspectRatio,
    uiScale: s.uiScale,
    gridColumns: s.home.gridColumns,
    wallpaperDim: s.home.wallpaperDim,
    wallpaperBlur: s.home.wallpaperBlur,
  );

  final String? background;
  final double cornerRadiusFraction;
  final double overscanSafeAreaFraction;
  final double tileAspectRatio;
  final double uiScale;
  final int gridColumns;
  final double wallpaperDim;
  final double wallpaperBlur;

  @override
  bool operator ==(Object other) =>
      other is HomeLayout &&
      other.background == background &&
      other.cornerRadiusFraction == cornerRadiusFraction &&
      other.overscanSafeAreaFraction == overscanSafeAreaFraction &&
      other.tileAspectRatio == tileAspectRatio &&
      other.uiScale == uiScale &&
      other.gridColumns == gridColumns &&
      other.wallpaperDim == wallpaperDim &&
      other.wallpaperBlur == wallpaperBlur;

  @override
  int get hashCode => Object.hash(
    background,
    cornerRadiusFraction,
    overscanSafeAreaFraction,
    tileAspectRatio,
    uiScale,
    gridColumns,
    wallpaperDim,
    wallpaperBlur,
  );
}
