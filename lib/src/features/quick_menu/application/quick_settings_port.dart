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

/// État lu au moment d'ouvrir le menu. Une valeur nulle signifie « non
/// disponible » : la ligne est grisée.
@immutable
class QuickSettings {
  const QuickSettings({
    this.brightness,
    this.volume,
    this.profiles = const [],
    this.profile,
    this.tdp,
  });

  static const unavailable = QuickSettings();

  /// 0..1.
  final double? brightness;

  /// 0..1.
  final double? volume;

  /// Identifiants (`low-power`, `balanced`, `performance`, `custom`…).
  final List<String> profiles;
  final String? profile;

  /// Null quand l'interface TDP n'est pas exposée (profil non `custom`).
  final TdpRange? tdp;

  bool get hasProfiles => profiles.isNotEmpty && profile != null;

  QuickSettings copyWith({
    double? brightness,
    double? volume,
    String? profile,
    TdpRange? tdp,
  }) => QuickSettings(
    brightness: brightness ?? this.brightness,
    volume: volume ?? this.volume,
    profiles: profiles,
    profile: profile ?? this.profile,
    tdp: tdp ?? this.tdp,
  );
}

enum QuickSetting { brightness, volume, performanceProfile, tdp, gpuClock }

/// Un réglage refusé ou impossible.
class QuickSettingsException implements Exception {
  const QuickSettingsException(this.setting, this.message);

  final QuickSetting setting;
  final String message;

  @override
  String toString() => message;
}

abstract interface class QuickSettingsPort {
  Future<QuickSettings> read();
  Future<void> setBrightness(double value);
  Future<void> setVolume(double value);
  Future<void> setPerformanceProfile(String id);
  Future<void> setTdp(int watts);

  /// Fréquence GPU fixe en MHz ; null rend la main au pilote (`auto`).
  Future<void> setGpuClock(int? mhz);
}

/// Repli : le menu s'ouvre, tout est grisé, toute écriture échoue avec un
/// message traduit.
class UnsupportedQuickSettings implements QuickSettingsPort {
  const UnsupportedQuickSettings();

  static const reason = 'Quick settings are not available on this platform';

  @override
  Future<QuickSettings> read() async => QuickSettings.unavailable;
  @override
  Future<void> setBrightness(double value) async =>
      throw const QuickSettingsException(QuickSetting.brightness, reason);
  @override
  Future<void> setVolume(double value) async =>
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
}
