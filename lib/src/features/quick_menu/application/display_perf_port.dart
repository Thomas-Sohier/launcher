// Contrat des réglages d'affichage par jeu (limite FPS, fréquence, scaling,
// netteté, tearing, VRS). Intentions seulement : aucun atome, fichier ni bus
// ne traverse la frontière. Implémentation Linux/gamescope :
// `linux_display_perf.dart`, choix unique dans `providers/perf_providers.dart`.

import 'package:flutter/foundation.dart';

enum ScalingFilter { linear, nearest, fsr, nis, pixel }

enum ScalingMode { auto, integer, fit, fill, stretch }

enum VrsMode { off, x2 }

enum DisplayPerfSetting {
  fpsLimit,
  refreshRate,
  scalingFilter,
  scalingMode,
  sharpness,
  allowTearing,
  vrs,
}

/// Valeurs courantes. Null = non lisible ou non supporté : la ligne est grisée.
@immutable
class DisplayPerfState {
  const DisplayPerfState({
    this.fpsLimit,
    this.refreshRate,
    this.scalingFilter,
    this.scalingMode,
    this.sharpness,
    this.allowTearing,
    this.vrs,
    this.screenRates = const [],
  });

  static const unavailable = DisplayPerfState();

  /// Images par seconde ; 0 = pas de limite.
  final int? fpsLimit;

  /// Hz ; 0 = fréquence dynamique désactivée.
  final int? refreshRate;
  final ScalingFilter? scalingFilter;
  final ScalingMode? scalingMode;

  /// 0..[DisplayPerfPort.maxSharpness], le maximum étant le plus net.
  final int? sharpness;
  final bool? allowTearing;

  /// Null quand la session n'expose pas le VRS.
  final VrsMode? vrs;

  /// Fréquences (Hz) entre lesquelles l'écran bascule ; vide = inconnues.
  final List<int> screenRates;

  @override
  bool operator ==(Object other) =>
      other is DisplayPerfState &&
      other.fpsLimit == fpsLimit &&
      other.refreshRate == refreshRate &&
      other.scalingFilter == scalingFilter &&
      other.scalingMode == scalingMode &&
      other.sharpness == sharpness &&
      other.allowTearing == allowTearing &&
      other.vrs == vrs &&
      listEquals(other.screenRates, screenRates);

  @override
  int get hashCode => Object.hash(
    fpsLimit,
    refreshRate,
    scalingFilter,
    scalingMode,
    sharpness,
    allowTearing,
    vrs,
    Object.hashAll(screenRates),
  );
}

class DisplayPerfException implements Exception {
  const DisplayPerfException(this.setting, this.message);

  final DisplayPerfSetting setting;
  final String message;

  @override
  String toString() => message;
}

abstract interface class DisplayPerfPort {
  static const maxSharpness = 20;

  Future<DisplayPerfState> read();

  /// Fréquence (Hz) à laquelle l'écran tourne vraiment ; null = inconnue.
  Future<int?> readActiveRate();

  /// Libère les ressources du backend.
  Future<void> dispose();

  /// 0 = pas de limite.
  Future<void> setFpsLimit(int fps);

  /// 0 = fréquence dynamique désactivée.
  Future<void> setRefreshRate(int hz);
  Future<void> setScalingFilter(ScalingFilter filter);
  Future<void> setScalingMode(ScalingMode mode);

  /// 0..[maxSharpness], [maxSharpness] = le plus net.
  Future<void> setSharpness(int level);
  Future<void> setAllowTearing({required bool allow});
  Future<void> setVrs(VrsMode mode);
}

/// Repli : tout est grisé, toute écriture échoue avec un message traduit.
class UnsupportedDisplayPerf implements DisplayPerfPort {
  const UnsupportedDisplayPerf();

  static const reason = 'Display tuning is not available on this platform';

  @override
  Future<DisplayPerfState> read() async => DisplayPerfState.unavailable;
  @override
  Future<int?> readActiveRate() async => null;
  @override
  Future<void> dispose() async {}
  @override
  Future<void> setFpsLimit(int fps) async =>
      throw const DisplayPerfException(DisplayPerfSetting.fpsLimit, reason);
  @override
  Future<void> setRefreshRate(int hz) async =>
      throw const DisplayPerfException(DisplayPerfSetting.refreshRate, reason);
  @override
  Future<void> setScalingFilter(ScalingFilter filter) async =>
      throw const DisplayPerfException(
        DisplayPerfSetting.scalingFilter,
        reason,
      );
  @override
  Future<void> setScalingMode(ScalingMode mode) async =>
      throw const DisplayPerfException(DisplayPerfSetting.scalingMode, reason);
  @override
  Future<void> setSharpness(int level) async =>
      throw const DisplayPerfException(DisplayPerfSetting.sharpness, reason);
  @override
  Future<void> setAllowTearing({required bool allow}) async =>
      throw const DisplayPerfException(DisplayPerfSetting.allowTearing, reason);
  @override
  Future<void> setVrs(VrsMode mode) async =>
      throw const DisplayPerfException(DisplayPerfSetting.vrs, reason);
}
