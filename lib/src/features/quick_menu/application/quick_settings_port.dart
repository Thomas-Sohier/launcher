// Contrat des réglages rapides (menu rapide) : luminosité, volume, profil de
// performance, TDP. Intentions seulement : aucune commande, bus ni chemin ne
// traverse la frontière. Implémentation Linux : `linux_quick_settings.dart`,
// choix unique dans `providers/quick_settings_providers.dart`.

import 'package:flutter/foundation.dart';

/// Plage et valeur courante du TDP, en watts.
@immutable
class TdpRange {
  const TdpRange({required this.min, required this.max, required this.current});

  final int min;
  final int max;
  final int current;

  TdpRange withCurrent(int watts) =>
      TdpRange(min: min, max: max, current: watts.clamp(min, max));

  @override
  bool operator ==(Object other) =>
      other is TdpRange &&
      other.min == min &&
      other.max == max &&
      other.current == current;

  @override
  int get hashCode => Object.hash(min, max, current);
}

/// Fréquence GPU manuelle, en MHz. [current] n'a de sens que si [manual] ;
/// sinon le pilote gère la fréquence (« auto »).
@immutable
class GpuClockRange {
  const GpuClockRange({
    required this.min,
    required this.max,
    required this.current,
    required this.manual,
  });

  static const step = 100;

  final int min;
  final int max;
  final int current;
  final bool manual;

  int get effectiveMax => max < min ? min : max;

  /// Un cran dans [direction] : auto, [min], [min]+[step]… [max]. Pas de
  /// retour de [max] vers auto.
  GpuClockRange stepped(int direction) {
    final safeMax = effectiveMax;
    if (!manual) {
      return direction > 0
          ? GpuClockRange(min: min, max: safeMax, current: min, manual: true)
          : GpuClockRange(
              min: min,
              max: safeMax,
              current: current.clamp(min, safeMax),
              manual: false,
            );
    }
    final next = current.clamp(min, safeMax) + direction * step;
    if (next < min) {
      return GpuClockRange(
        min: min,
        max: safeMax,
        current: current.clamp(min, safeMax),
        manual: false,
      );
    }
    return GpuClockRange(
      min: min,
      max: safeMax,
      current: next.clamp(min, safeMax),
      manual: true,
    );
  }

  /// MHz à écrire ; null = rendre la main au pilote.
  int? get target => manual ? current : null;

  @override
  bool operator ==(Object other) =>
      other is GpuClockRange &&
      other.min == min &&
      other.max == max &&
      other.current == current &&
      other.manual == manual;

  @override
  int get hashCode => Object.hash(min, max, current, manual);
}

/// Plage et valeur courante des cœurs CPU logiques actifs.
@immutable
class CpuCoresRange {
  const CpuCoresRange({
    required this.min,
    required this.max,
    required this.current,
  });

  final int min;
  final int max;
  final int current;

  CpuCoresRange withCurrent(int count) =>
      CpuCoresRange(min: min, max: max, current: count.clamp(min, max));

  @override
  bool operator ==(Object other) =>
      other is CpuCoresRange &&
      other.min == min &&
      other.max == max &&
      other.current == current;

  @override
  int get hashCode => Object.hash(min, max, current);
}

/// État lu au moment d'ouvrir le menu. Une valeur nulle signifie « non
/// disponible » : la ligne est grisée.
@immutable
class QuickSettings {
  const QuickSettings({
    this.brightness,
    this.volume,
    this.volumeMuted = false,
    this.profiles = const [],
    this.profile,
    this.tdp,
    this.gpuClock,
    this.cpuBoost,
    this.smtEnabled,
    this.cpuCores,
  });

  static const unavailable = QuickSettings();

  /// 0..1.
  final double? brightness;

  /// 0..1.
  final double? volume;

  /// Whether the default audio output is muted.
  final bool volumeMuted;

  /// Identifiants (`low-power`, `balanced`, `performance`, `custom`…).
  final List<String> profiles;
  final String? profile;

  /// Null quand l'interface TDP n'est pas exposée (profil non `custom`).
  final TdpRange? tdp;

  /// Null quand l'interface GPU n'est pas exposée.
  final GpuClockRange? gpuClock;

  /// Null quand le contrôle du turbo boost CPU n'est pas exposé.
  final bool? cpuBoost;

  /// Null quand le contrôle du SMT n'est pas exposé.
  final bool? smtEnabled;

  /// Null quand le contrôle du nombre de cœurs CPU n'est pas exposé.
  final CpuCoresRange? cpuCores;

  bool get hasProfiles => profiles.isNotEmpty && profile != null;

  QuickSettings copyWith({
    double? brightness,
    double? volume,
    bool? volumeMuted,
    String? profile,
    TdpRange? tdp,
    GpuClockRange? gpuClock,
    bool? cpuBoost,
    bool? smtEnabled,
    CpuCoresRange? cpuCores,
  }) => QuickSettings(
    brightness: brightness ?? this.brightness,
    volume: volume ?? this.volume,
    volumeMuted: volumeMuted ?? this.volumeMuted,
    profiles: profiles,
    profile: profile ?? this.profile,
    tdp: tdp ?? this.tdp,
    gpuClock: gpuClock ?? this.gpuClock,
    cpuBoost: cpuBoost ?? this.cpuBoost,
    smtEnabled: smtEnabled ?? this.smtEnabled,
    cpuCores: cpuCores ?? this.cpuCores,
  );

  @override
  bool operator ==(Object other) =>
      other is QuickSettings &&
      other.brightness == brightness &&
      other.volume == volume &&
      other.volumeMuted == volumeMuted &&
      listEquals(other.profiles, profiles) &&
      other.profile == profile &&
      other.tdp == tdp &&
      other.gpuClock == gpuClock &&
      other.cpuBoost == cpuBoost &&
      other.smtEnabled == smtEnabled &&
      other.cpuCores == cpuCores;

  @override
  int get hashCode => Object.hash(
    brightness,
    volume,
    volumeMuted,
    Object.hashAll(profiles),
    profile,
    tdp,
    gpuClock,
    cpuBoost,
    smtEnabled,
    cpuCores,
  );
}

enum QuickSetting {
  brightness,
  volume,
  performanceProfile,
  tdp,
  gpuClock,
  cpuBoost,
  smt,
  cpuCores,
}

/// Un réglage refusé ou impossible.
class QuickSettingsException implements Exception {
  const QuickSettingsException(this.setting, this.message);

  final QuickSetting setting;
  final String message;

  @override
  String toString() => message;
}

/// Le seul profil de performance qui permet de régler le TDP.
const customProfile = 'custom';

/// Attente injectée (les tests n'attendent pas).
typedef Delay = Future<void> Function(Duration duration);

/// Le TDP apparaît un peu après le passage en [customProfile] : quelques
/// relectures bornées, rien qui reste en route. Nul s'il n'apparaît jamais.
Future<TdpRange?> waitForTdp(QuickSettingsPort port, Delay delay) async {
  const attempts = 20;
  const interval = Duration(milliseconds: 100);
  for (var i = 1; ; i++) {
    final tdp = await port.readTdp();
    if (tdp != null || i == attempts) return tdp;
    await delay(interval);
  }
}

abstract interface class QuickSettingsPort {
  Future<QuickSettings> read();

  /// La luminosité seule (0..1), nulle sans rétroéclairage.
  Future<double?> readBrightness();
  Future<void> setBrightness(double value);
  Future<void> setVolume(double value);
  Future<void> setVolumeMuted({required bool muted});
  Future<void> setPerformanceProfile(String id);
  Future<void> setTdp(int watts);

  /// Le TDP seul, nul tant que la console ne l'expose pas (hors profil
  /// [customProfile]).
  Future<TdpRange?> readTdp();

  /// Fréquence GPU fixe en MHz ; null rend la main au pilote (`auto`).
  Future<void> setGpuClock(int? mhz);

  /// Active ou coupe le turbo boost CPU.
  Future<void> setCpuBoost({required bool enabled});

  /// Active ou coupe le SMT (hyper-threading).
  Future<void> setSmt({required bool enabled});

  /// Fixe le nombre de cœurs CPU logiques actifs.
  Future<void> setCpuCores(int count);

  /// Libère les ressources du backend.
  Future<void> dispose();
}

/// Repli : le menu s'ouvre, tout est grisé, toute écriture échoue avec un
/// message traduit.
class UnsupportedQuickSettings implements QuickSettingsPort {
  const UnsupportedQuickSettings();

  static const reason = 'Quick settings are not available on this platform';

  @override
  Future<TdpRange?> readTdp() async => null;

  @override
  Future<QuickSettings> read() async => QuickSettings.unavailable;
  @override
  Future<double?> readBrightness() async => null;
  @override
  Future<void> dispose() async {}
  @override
  Future<void> setBrightness(double value) async =>
      throw const QuickSettingsException(QuickSetting.brightness, reason);
  @override
  Future<void> setVolume(double value) async =>
      throw const QuickSettingsException(QuickSetting.volume, reason);
  @override
  Future<void> setVolumeMuted({required bool muted}) async =>
      throw const QuickSettingsException(QuickSetting.volume, reason);
  @override
  Future<void> setPerformanceProfile(String id) async =>
      throw const QuickSettingsException(
        QuickSetting.performanceProfile,
        reason,
      );
  @override
  Future<void> setTdp(int watts) async =>
      throw const QuickSettingsException(QuickSetting.tdp, reason);
  @override
  Future<void> setGpuClock(int? mhz) async =>
      throw const QuickSettingsException(QuickSetting.gpuClock, reason);
  @override
  Future<void> setCpuBoost({required bool enabled}) async =>
      throw const QuickSettingsException(QuickSetting.cpuBoost, reason);
  @override
  Future<void> setSmt({required bool enabled}) async =>
      throw const QuickSettingsException(QuickSetting.smt, reason);
  @override
  Future<void> setCpuCores(int count) async =>
      throw const QuickSettingsException(QuickSetting.cpuCores, reason);
}
