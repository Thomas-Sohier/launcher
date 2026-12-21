// Profil de performance d'un jeu : réglages d'affichage, de puissance et de
// HUD appliqués pendant qu'il tourne. Chaque champ nul signifie « hériter » :
// du global pour un profil de jeu, de l'état de la console pour le global.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';

enum PerfField {
  fpsLimit,
  refreshRate,
  scalingMode,
  scalingFilter,
  sharpness,
  allowTearing,
  vrs,
  performanceProfile,
  tdpWatts,
  gpuClockMhz,
  perfOverlayLevel,
}

@immutable
class GamePerfProfile {
  const GamePerfProfile({
    this.enabled = true,
    this.fpsLimit,
    this.refreshRate,
    this.scalingMode,
    this.scalingFilter,
    this.sharpness,
    this.allowTearing,
    this.vrs,
    this.performanceProfile,
    this.tdpWatts,
    this.gpuClockMhz,
    this.perfOverlayLevel,
  });

  static const empty = GamePerfProfile();

  /// Faux : le profil est ignoré sans être effacé.
  final bool enabled;
  final int? fpsLimit;
  final int? refreshRate;
  final ScalingMode? scalingMode;
  final ScalingFilter? scalingFilter;
  final int? sharpness;
  final bool? allowTearing;
  final VrsMode? vrs;
  final String? performanceProfile;
  final int? tdpWatts;
  final int? gpuClockMhz;
  final PerfOverlayLevel? perfOverlayLevel;

  Object? valueOf(PerfField field) => switch (field) {
    PerfField.fpsLimit => fpsLimit,
    PerfField.refreshRate => refreshRate,
    PerfField.scalingMode => scalingMode,
    PerfField.scalingFilter => scalingFilter,
    PerfField.sharpness => sharpness,
    PerfField.allowTearing => allowTearing,
    PerfField.vrs => vrs,
    PerfField.performanceProfile => performanceProfile,
    PerfField.tdpWatts => tdpWatts,
    PerfField.gpuClockMhz => gpuClockMhz,
    PerfField.perfOverlayLevel => perfOverlayLevel,
  };

  /// Champs renseignés.
  Set<PerfField> get fields => {
    for (final f in PerfField.values)
      if (valueOf(f) != null) f,
  };

  bool get isEmpty => fields.isEmpty;

  /// Ce profil, ses champs nuls complétés par [base].
  GamePerfProfile over(GamePerfProfile base) => GamePerfProfile(
    fpsLimit: fpsLimit ?? base.fpsLimit,
    refreshRate: refreshRate ?? base.refreshRate,
    scalingMode: scalingMode ?? base.scalingMode,
    scalingFilter: scalingFilter ?? base.scalingFilter,
    sharpness: sharpness ?? base.sharpness,
    allowTearing: allowTearing ?? base.allowTearing,
    vrs: vrs ?? base.vrs,
    performanceProfile: performanceProfile ?? base.performanceProfile,
    tdpWatts: tdpWatts ?? base.tdpWatts,
    gpuClockMhz: gpuClockMhz ?? base.gpuClockMhz,
    perfOverlayLevel: perfOverlayLevel ?? base.perfOverlayLevel,
  );

  /// Copie avec un champ remplacé ; [value] nul remet le champ à « hériter ».
  GamePerfProfile withField(PerfField field, Object? value) => GamePerfProfile(
    enabled: enabled,
    fpsLimit: field == PerfField.fpsLimit ? value as int? : fpsLimit,
    refreshRate: field == PerfField.refreshRate ? value as int? : refreshRate,
    scalingMode: field == PerfField.scalingMode
        ? value as ScalingMode?
        : scalingMode,
    scalingFilter: field == PerfField.scalingFilter
        ? value as ScalingFilter?
        : scalingFilter,
    sharpness: field == PerfField.sharpness ? value as int? : sharpness,
    allowTearing: field == PerfField.allowTearing
        ? value as bool?
        : allowTearing,
    vrs: field == PerfField.vrs ? value as VrsMode? : vrs,
    performanceProfile: field == PerfField.performanceProfile
        ? value as String?
        : performanceProfile,
    tdpWatts: field == PerfField.tdpWatts ? value as int? : tdpWatts,
    gpuClockMhz: field == PerfField.gpuClockMhz ? value as int? : gpuClockMhz,
    perfOverlayLevel: field == PerfField.perfOverlayLevel
        ? value as PerfOverlayLevel?
        : perfOverlayLevel,
  );

  GamePerfProfile withEnabled(bool value) => GamePerfProfile(
    enabled: value,
    fpsLimit: fpsLimit,
    refreshRate: refreshRate,
    scalingMode: scalingMode,
    scalingFilter: scalingFilter,
    sharpness: sharpness,
    allowTearing: allowTearing,
    vrs: vrs,
    performanceProfile: performanceProfile,
    tdpWatts: tdpWatts,
    gpuClockMhz: gpuClockMhz,
    perfOverlayLevel: perfOverlayLevel,
  );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    for (final f in PerfField.values)
      if (valueOf(f) case final v?) f.name: v is Enum ? v.name : v,
  };

  /// Tolérant : un champ illisible redevient « hériter ».
  factory GamePerfProfile.fromJson(Map<Object?, Object?> json) {
    int? i(String k) => json[k] is int ? json[k]! as int : null;
    T? e<T extends Enum>(String k, List<T> values) {
      final raw = json[k];
      for (final v in values) {
        if (v.name == raw) return v;
      }
      return null;
    }

    return GamePerfProfile(
      enabled: json['enabled'] is bool ? json['enabled']! as bool : true,
      fpsLimit: i('fpsLimit'),
      refreshRate: i('refreshRate'),
      scalingMode: e('scalingMode', ScalingMode.values),
      scalingFilter: e('scalingFilter', ScalingFilter.values),
      sharpness: i('sharpness'),
      allowTearing: json['allowTearing'] is bool
          ? json['allowTearing']! as bool
          : null,
      vrs: e('vrs', VrsMode.values),
      performanceProfile: json['performanceProfile'] is String
          ? json['performanceProfile']! as String
          : null,
      tdpWatts: i('tdpWatts'),
      gpuClockMhz: i('gpuClockMhz'),
      perfOverlayLevel: e('perfOverlayLevel', PerfOverlayLevel.values),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GamePerfProfile && mapEquals(other.toJson(), toJson());

  @override
  int get hashCode => Object.hashAll(toJson().entries.map((e) => e.value));
}

/// Le profil global et les profils propres à un jeu (clé : `app.id`).
@immutable
class PerfProfiles {
  const PerfProfiles({
    this.global = GamePerfProfile.empty,
    this.apps = const {},
  });

  static const empty = PerfProfiles();

  final GamePerfProfile global;
  final Map<String, GamePerfProfile> apps;

  /// Le global quand il est actif, sinon rien.
  GamePerfProfile get activeGlobal =>
      global.enabled ? global : GamePerfProfile.empty;

  /// Global + override du jeu quand celui-ci est actif.
  GamePerfProfile effectiveFor(String appId) {
    final override = apps[appId];
    if (override == null || !override.enabled) return activeGlobal;
    return override.over(activeGlobal);
  }

  PerfProfiles withGlobal(GamePerfProfile profile) =>
      PerfProfiles(global: profile, apps: apps);

  PerfProfiles withApp(String appId, GamePerfProfile profile) =>
      PerfProfiles(global: global, apps: {...apps, appId: profile});

  /// « Réinitialiser sur le global ».
  PerfProfiles withoutApp(String appId) =>
      PerfProfiles(global: global, apps: {...apps}..remove(appId));
}
