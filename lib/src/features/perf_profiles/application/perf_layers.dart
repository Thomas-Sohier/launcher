// Couches transitoires au-dessus du profil d'un jeu (AC/batterie, mode éco,
// économie d'énergie d'accueil), sans effet de bord : ce qu'elles veulent à
// partir de ce qu'il y a dessous. Priorité : état d'avant < profil enregistré <
// AC/batterie < plafond. Un champ réglé à la main échappe à la couche.

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';

/// Profil secteur / batterie. Sur secteur, des valeurs fixes ; sur batterie, un
/// plafond : un jeu réglé plus bas garde son réglage.
typedef PowerTarget = ({bool pluggedIn, int tdpWatts, int refreshRate});

/// Un plafond : il ne fait qu'abaisser.
@immutable
sealed class PerfCap {
  const PerfCap({
    required this.tdpWatts,
    required this.fpsLimit,
    required this.refreshRate,
  });

  final int tdpWatts;
  final int fpsLimit;
  final int refreshRate;

  @override
  bool operator ==(Object other) =>
      other is PerfCap &&
      other.runtimeType == runtimeType &&
      other.tdpWatts == tdpWatts &&
      other.fpsLimit == fpsLimit &&
      other.refreshRate == refreshRate;

  @override
  int get hashCode => Object.hash(runtimeType, tdpWatts, fpsLimit, refreshRate);
}

/// Accueil : la limite d'images ne suit que la baisse de fréquence (sous
/// gamescope, la dalle ne descend pas sans elle).
final class HomeCap extends PerfCap {
  const HomeCap({
    required super.tdpWatts,
    required super.fpsLimit,
    required super.refreshRate,
  });
}

/// Mode éco sur batterie faible : abaisse aussi la préférence d'énergie CPU et
/// coupe le turbo.
final class EcoCap extends PerfCap {
  const EcoCap({
    required super.tdpWatts,
    required super.fpsLimit,
    required super.refreshRate,
  });
}

/// Champs que chaque couche gère : elle laisse tranquille celui que le joueur
/// règle à la main.
const powerSourceFields = {
  PerfField.tdpWatts,
  PerfField.performanceProfile,
  PerfField.refreshRate,
};
const ecoCapFields = {
  ...powerSourceFields,
  PerfField.fpsLimit,
  PerfField.epp,
  PerfField.cpuBoost,
};

/// Ce qu'il y a sous les couches, et ce que la machine sait faire.
@immutable
class LayerInput {
  const LayerInput({
    this.fpsLimit,
    this.refreshRate,
    this.activeRate,
    this.screenRates = const [],
    this.performanceProfile,
    this.tdpWatts,
    this.epp,
    this.eppOptions = const [],
    this.cpuBoost,
  });

  final int? fpsLimit;
  final int? refreshRate;

  /// Fréquence réelle, utile quand [refreshRate] est dynamique (0) ou inconnue.
  final int? activeRate;
  final List<int> screenRates;
  final String? performanceProfile;
  final int? tdpWatts;
  final String? epp;
  final List<String> eppOptions;
  final bool? cpuBoost;
}

/// TDP voulu. [onlyLower] : la valeur dessous est inconnue (profil autre que
/// `custom`), ne rien faire si la machine est déjà plus économe.
typedef TdpGoal = ({int watts, bool onlyLower});

/// Un champ nul : les couches n'en disent rien, la valeur dessous vaut.
typedef LayerPlan = ({
  int? refreshRate,
  int? fpsLimit,
  String? epp,
  bool? cpuBoost,
  TdpGoal? tdp,
});

/// Les couches ne disent rien des champs de [powerSourceOverrides] et
/// [capOverrides], réglés à la main.
LayerPlan planLayers(
  LayerInput under, {
  PowerTarget? powerSource,
  PerfCap? cap,
  Set<PerfField> powerSourceOverrides = const {},
  Set<PerfField> capOverrides = const {},
}) {
  var rate = under.refreshRate;
  if (powerSource != null &&
      !powerSourceOverrides.contains(PerfField.refreshRate) &&
      rate != null &&
      (under.screenRates.isEmpty ||
          under.screenRates.contains(powerSource.refreshRate)) &&
      // 0 = fréquence dynamique, pas une fréquence plus basse.
      (powerSource.pluggedIn || rate <= 0 || rate > powerSource.refreshRate)) {
    rate = powerSource.refreshRate;
  }
  final capsRate =
      cap != null &&
      !capOverrides.contains(PerfField.refreshRate) &&
      _isAbove(rate, under, cap.refreshRate);
  if (capsRate) rate = cap.refreshRate;

  var fps = under.fpsLimit;
  final capsFps = switch (cap) {
    HomeCap() => capsRate,
    EcoCap() => !capOverrides.contains(PerfField.fpsLimit),
    null => false,
  };
  // 0 = pas de limite.
  if (capsFps && fps != null && (fps == 0 || fps > cap!.fpsLimit)) {
    fps = cap!.fpsLimit;
  }

  final epp =
      cap is EcoCap &&
          !capOverrides.contains(PerfField.epp) &&
          under.epp != null &&
          under.eppOptions.contains('power')
      ? 'power'
      : null;

  return (
    refreshRate: rate == under.refreshRate ? null : rate,
    fpsLimit: fps == under.fpsLimit ? null : fps,
    epp: epp == under.epp ? null : epp,
    cpuBoost:
        cap is EcoCap &&
            !capOverrides.contains(PerfField.cpuBoost) &&
            (under.cpuBoost ?? false)
        ? false
        : null,
    tdp: _tdpGoal(
      under,
      powerSourceOverrides.contains(PerfField.tdpWatts) ? null : powerSource,
      capOverrides.contains(PerfField.tdpWatts) ? null : cap,
    ),
  );
}

bool _isAbove(int? rate, LayerInput under, int max) {
  if (under.screenRates.isEmpty) return rate != null && rate > max;
  if (!under.screenRates.contains(max)) return false;
  if (rate != null && rate > 0) return rate > max;
  final active = under.activeRate;
  return active == null || active > max;
}

TdpGoal? _tdpGoal(LayerInput under, PowerTarget? powerSource, PerfCap? cap) {
  final beneath = under.performanceProfile == customProfile
      ? under.tdpWatts
      : null;
  // Sur batterie, `low-power` est déjà plus économe : la couche s'efface.
  if (powerSource != null &&
      (powerSource.pluggedIn || under.performanceProfile != 'low-power')) {
    var watts = powerSource.tdpWatts;
    if (!powerSource.pluggedIn && beneath != null) watts = min(watts, beneath);
    if (cap != null) watts = min(watts, cap.tdpWatts);
    return (watts: watts, onlyLower: false);
  }
  if (cap == null) return null;
  return beneath == null
      ? (watts: cap.tdpWatts, onlyLower: true)
      : (watts: min(beneath, cap.tdpWatts), onlyLower: false);
}
