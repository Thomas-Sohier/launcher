// Profil de performance d'un jeu : réglages d'affichage, de puissance et de
// HUD appliqués pendant qu'il tourne. Chaque champ nul signifie « hériter » :
// du global pour un profil de jeu, de l'état de la console pour le global.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/perf_overlay_port.dart';

enum PerfField {
  fpsLimit,
  refreshRate,
  scalingMode,
  scalingFilter,
  sharpness,
  displayScalePercent,
  renderScalePercent,
  vramLimitMb,
  allowTearing,
  vrs,
  performanceProfile,
  tdpWatts,
  tdpBoostCapped,
  tdpSpptWatts,
  tdpFpptWatts,
  thermalLimitC,
  autoTdpEnabled,
  autoTdpMinWatts,
  gpuClockMhz,
  gpuClockMinMhz,
  cpuBoost,
  cpuMaxFreqMhz,
  smtEnabled,
  cpuCores,
  cpuAffinityCores,
  epp,
  perfOverlayLevel,
}

final _envKeyPattern = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

/// Whether [key] is a valid POSIX environment variable name.
bool isValidEnvKey(String key) => _envKeyPattern.hasMatch(key);

String? _normalizeRunner(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

Map<String, String> _sanitizeEnv(Map<String, String> env) => Map.unmodifiable({
  for (final MapEntry(:key, :value) in env.entries)
    if (isValidEnvKey(key)) key: value,
});

/// Parses `KEY=VALUE` assignments separated by newlines or whitespace.
///
/// Supports single- and double-quoted values (with `\"` / `\\` escapes inside
/// double quotes), ignores `#` comments, tokens without `=`, and invalid POSIX
/// variable names.
Map<String, String> parseEnvAssignments(String raw) {
  final result = <String, String>{};
  var i = 0;
  final n = raw.length;
  bool isSpace(int code) =>
      code == 0x20 || code == 0x09 || code == 0x0A || code == 0x0D;
  while (i < n) {
    while (i < n && isSpace(raw.codeUnitAt(i))) {
      i++;
    }
    if (i >= n) break;
    if (raw.codeUnitAt(i) == 0x23 /* # */ ) {
      while (i < n && raw.codeUnitAt(i) != 0x0A) {
        i++;
      }
      continue;
    }
    final keyStart = i;
    var eq = -1;
    while (i < n && !isSpace(raw.codeUnitAt(i))) {
      if (raw.codeUnitAt(i) == 0x3D /* = */ && eq < 0) {
        eq = i;
        break;
      }
      i++;
    }
    if (eq < 0) {
      continue;
    }
    final key = raw.substring(keyStart, eq);
    i = eq + 1;
    final value = StringBuffer();
    if (i < n &&
        (raw.codeUnitAt(i) == 0x22 /* " */ ||
            raw.codeUnitAt(i) == 0x27 /* ' */ )) {
      final quote = raw.codeUnitAt(i++);
      while (i < n) {
        final code = raw.codeUnitAt(i++);
        if (code == quote) break;
        if (quote == 0x22 && code == 0x5C /* \ */ && i < n) {
          final next = raw.codeUnitAt(i);
          if (next == 0x22 || next == 0x5C) {
            value.writeCharCode(next);
            i++;
            continue;
          }
        }
        value.writeCharCode(code);
      }
    } else {
      final valStart = i;
      while (i < n && !isSpace(raw.codeUnitAt(i))) {
        i++;
      }
      value.write(raw.substring(valStart, i));
    }
    if (isValidEnvKey(key)) {
      result[key] = value.toString();
    }
  }
  return Map.unmodifiable(result);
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
    this.displayScalePercent,
    this.renderScalePercent,
    this.vramLimitMb,
    this.allowTearing,
    this.vrs,
    this.performanceProfile,
    this.tdpWatts,
    this.tdpBoostCapped,
    this.tdpSpptWatts,
    this.tdpFpptWatts,
    this.thermalLimitC,
    this.autoTdpEnabled,
    this.autoTdpMinWatts,
    this.gpuClockMhz,
    this.gpuClockMinMhz,
    this.cpuBoost,
    this.cpuMaxFreqMhz,
    this.smtEnabled,
    this.cpuCores,
    this.cpuAffinityCores,
    this.epp,
    this.perfOverlayLevel,
    this.enhancements = const {},
    this.customRunner,
    this.customEnv = const {},
  });

  static const empty = GamePerfProfile();

  /// Sensible defaults when a user explicitly enables these tuning controls.
  static const defaultVramLimitMb = 6144;
  static const defaultThermalLimitC = 85;
  static const defaultAutoTdpMinWatts = 8;

  /// Faux : le profil est ignoré sans être effacé.
  final bool enabled;
  final int? fpsLimit;
  final int? refreshRate;
  final ScalingMode? scalingMode;
  final ScalingFilter? scalingFilter;
  final int? sharpness;

  /// Optional per-game toolkit display scale percentage (`100`..`250`, step
  /// `25`), applied at launch via `QT_SCALE_FACTOR`, `GDK_SCALE` and
  /// `GDK_DPI_SCALE`. Null inherits / leaves environment untouched.
  final int? displayScalePercent;

  /// Share of the screen's width and height a Steam game draws, gamescope
  /// enlarging the picture (`100`, `75`, `50`). Read when the game starts.
  final int? renderScalePercent;

  /// Optional per-game VRAM budget cap in MB applied at launch (`DXVK_CONFIG`
  /// and Mesa `override_vram_size`): `null` inherits/auto, `0` forces explicit
  /// Auto (overriding a global limit), `> 0` sets a custom limit in MB.
  final int? vramLimitMb;
  final bool? allowTearing;
  final VrsMode? vrs;
  final String? performanceProfile;
  final int? tdpWatts;

  /// Simple mode to cap sPPT/fPPT boost spikes relative to [tdpWatts]:
  /// `true` caps spikes to SPL+2W / SPL+5W when custom sPPT/fPPT are not set,
  /// `false` leaves firmware defaults.
  final bool? tdpBoostCapped;

  /// Slow PPT power limit in Watts (`null` = auto/inherit).
  final int? tdpSpptWatts;

  /// Fast PPT power limit in Watts (`null` = auto/inherit).
  final int? tdpFpptWatts;

  /// Target Tctl thermal limit in °C (65..95, `null` = auto/inherit).
  final int? thermalLimitC;

  /// Enables continuous dynamic Auto-TDP during gameplay (`null` = inherit/off).
  final bool? autoTdpEnabled;

  /// Minimum TDP floor in Watts for Auto-TDP (`null` = inherit).
  final int? autoTdpMinWatts;
  final int? gpuClockMhz;

  /// GPU minimum clock floor in MHz (`null` = inherit/auto, `0` = explicit
  /// Auto). Works together with [gpuClockMhz].
  final int? gpuClockMinMhz;
  final bool? cpuBoost;

  /// CPU maximum frequency cap in MHz (`null` = inherit/auto, `0` = explicit
  /// Auto/uncapped, `> 0` = MHz).
  final int? cpuMaxFreqMhz;
  final bool? smtEnabled;
  final int? cpuCores;

  /// Nombre de cœurs autorisés via l'affinité CPU (`sched_setaffinity`) :
  /// `null` hérite du global (tous les cœurs par défaut), `0` force tous les
  /// cœurs (pour désactiver une limite globale sur un jeu donné).
  final int? cpuAffinityCores;

  /// Préférence d'énergie CPU (`amd_pstate_epp`) : `null` hérite.
  final String? epp;
  final PerfOverlayLevel? perfOverlayLevel;

  /// Choix des améliorations graphiques (clé d'option → valeur), une clé
  /// absente héritant du global (ou de `[settings.enhancements]` avant
  /// migration). Lus au lancement par `EnhancementSession`, pas par
  /// `PerfProfileApplier`.
  final Map<String, String> enhancements;

  /// Exécuteur personnalisé appliqué au lancement (ex. `umu-run` ou chemin
  /// absolu). `null` ou vide hérite / laisse la commande inchangée.
  final String? customRunner;

  /// Variables d'environnement supplémentaires fusionnées au lancement (clés
  /// POSIX valides uniquement).
  final Map<String, String> customEnv;

  bool get hasLaunchOverrides =>
      _normalizeRunner(customRunner) != null || customEnv.isNotEmpty;

  Object? valueOf(PerfField field) => switch (field) {
    PerfField.fpsLimit => fpsLimit,
    PerfField.refreshRate => refreshRate,
    PerfField.scalingMode => scalingMode,
    PerfField.scalingFilter => scalingFilter,
    PerfField.sharpness => sharpness,
    PerfField.displayScalePercent => displayScalePercent,
    PerfField.renderScalePercent => renderScalePercent,
    PerfField.vramLimitMb => vramLimitMb,
    PerfField.allowTearing => allowTearing,
    PerfField.vrs => vrs,
    PerfField.performanceProfile => performanceProfile,
    PerfField.tdpWatts => tdpWatts,
    PerfField.tdpBoostCapped => tdpBoostCapped,
    PerfField.tdpSpptWatts => tdpSpptWatts,
    PerfField.tdpFpptWatts => tdpFpptWatts,
    PerfField.thermalLimitC => thermalLimitC,
    PerfField.autoTdpEnabled => autoTdpEnabled,
    PerfField.autoTdpMinWatts => autoTdpMinWatts,
    PerfField.gpuClockMhz => gpuClockMhz,
    PerfField.gpuClockMinMhz => gpuClockMinMhz,
    PerfField.cpuBoost => cpuBoost,
    PerfField.cpuMaxFreqMhz => cpuMaxFreqMhz,
    PerfField.smtEnabled => smtEnabled,
    PerfField.cpuCores => cpuCores,
    PerfField.cpuAffinityCores => cpuAffinityCores,
    PerfField.epp => epp,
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
    displayScalePercent: displayScalePercent ?? base.displayScalePercent,
    renderScalePercent: renderScalePercent ?? base.renderScalePercent,
    vramLimitMb: vramLimitMb ?? base.vramLimitMb,
    allowTearing: allowTearing ?? base.allowTearing,
    vrs: vrs ?? base.vrs,
    performanceProfile: performanceProfile ?? base.performanceProfile,
    tdpWatts: tdpWatts ?? base.tdpWatts,
    tdpBoostCapped: tdpBoostCapped ?? base.tdpBoostCapped,
    tdpSpptWatts: tdpSpptWatts ?? base.tdpSpptWatts,
    tdpFpptWatts: tdpFpptWatts ?? base.tdpFpptWatts,
    thermalLimitC: thermalLimitC ?? base.thermalLimitC,
    autoTdpEnabled: autoTdpEnabled ?? base.autoTdpEnabled,
    autoTdpMinWatts: autoTdpMinWatts ?? base.autoTdpMinWatts,
    gpuClockMhz: gpuClockMhz ?? base.gpuClockMhz,
    gpuClockMinMhz: gpuClockMinMhz ?? base.gpuClockMinMhz,
    cpuBoost: cpuBoost ?? base.cpuBoost,
    cpuMaxFreqMhz: cpuMaxFreqMhz ?? base.cpuMaxFreqMhz,
    smtEnabled: smtEnabled ?? base.smtEnabled,
    cpuCores: cpuCores ?? base.cpuCores,
    cpuAffinityCores: cpuAffinityCores ?? base.cpuAffinityCores,
    epp: epp ?? base.epp,
    perfOverlayLevel: perfOverlayLevel ?? base.perfOverlayLevel,
    enhancements: {...base.enhancements, ...enhancements},
    customRunner:
        _normalizeRunner(customRunner) ?? _normalizeRunner(base.customRunner),
    customEnv: _sanitizeEnv({...base.customEnv, ...customEnv}),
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
    displayScalePercent: field == PerfField.displayScalePercent
        ? value as int?
        : displayScalePercent,
    renderScalePercent: field == PerfField.renderScalePercent
        ? value as int?
        : renderScalePercent,
    vramLimitMb: field == PerfField.vramLimitMb ? value as int? : vramLimitMb,
    allowTearing: field == PerfField.allowTearing
        ? value as bool?
        : allowTearing,
    vrs: field == PerfField.vrs ? value as VrsMode? : vrs,
    performanceProfile: field == PerfField.performanceProfile
        ? value as String?
        : performanceProfile,
    tdpWatts: field == PerfField.tdpWatts ? value as int? : tdpWatts,
    tdpBoostCapped: field == PerfField.tdpBoostCapped
        ? value as bool?
        : tdpBoostCapped,
    tdpSpptWatts: field == PerfField.tdpSpptWatts
        ? value as int?
        : tdpSpptWatts,
    tdpFpptWatts: field == PerfField.tdpFpptWatts
        ? value as int?
        : tdpFpptWatts,
    thermalLimitC: field == PerfField.thermalLimitC
        ? value as int?
        : thermalLimitC,
    autoTdpEnabled: field == PerfField.autoTdpEnabled
        ? value as bool?
        : autoTdpEnabled,
    autoTdpMinWatts: field == PerfField.autoTdpMinWatts
        ? value as int?
        : autoTdpMinWatts,
    gpuClockMhz: field == PerfField.gpuClockMhz ? value as int? : gpuClockMhz,
    gpuClockMinMhz: field == PerfField.gpuClockMinMhz
        ? value as int?
        : gpuClockMinMhz,
    cpuBoost: field == PerfField.cpuBoost ? value as bool? : cpuBoost,
    cpuMaxFreqMhz: field == PerfField.cpuMaxFreqMhz
        ? value as int?
        : cpuMaxFreqMhz,
    smtEnabled: field == PerfField.smtEnabled ? value as bool? : smtEnabled,
    cpuCores: field == PerfField.cpuCores ? value as int? : cpuCores,
    cpuAffinityCores: field == PerfField.cpuAffinityCores
        ? value as int?
        : cpuAffinityCores,
    epp: field == PerfField.epp ? value as String? : epp,
    perfOverlayLevel: field == PerfField.perfOverlayLevel
        ? value as PerfOverlayLevel?
        : perfOverlayLevel,
    enhancements: enhancements,
    customRunner: customRunner,
    customEnv: customEnv,
  );

  /// Copie avec [field] remis à `null` (« hériter »).
  GamePerfProfile withoutField(PerfField field) => withField(field, null);

  GamePerfProfile withEnabled({required bool enabled}) => GamePerfProfile(
    enabled: enabled,
    fpsLimit: fpsLimit,
    refreshRate: refreshRate,
    scalingMode: scalingMode,
    scalingFilter: scalingFilter,
    sharpness: sharpness,
    displayScalePercent: displayScalePercent,
    renderScalePercent: renderScalePercent,
    vramLimitMb: vramLimitMb,
    allowTearing: allowTearing,
    vrs: vrs,
    performanceProfile: performanceProfile,
    tdpWatts: tdpWatts,
    tdpBoostCapped: tdpBoostCapped,
    tdpSpptWatts: tdpSpptWatts,
    tdpFpptWatts: tdpFpptWatts,
    thermalLimitC: thermalLimitC,
    autoTdpEnabled: autoTdpEnabled,
    autoTdpMinWatts: autoTdpMinWatts,
    gpuClockMhz: gpuClockMhz,
    gpuClockMinMhz: gpuClockMinMhz,
    cpuBoost: cpuBoost,
    cpuMaxFreqMhz: cpuMaxFreqMhz,
    smtEnabled: smtEnabled,
    cpuCores: cpuCores,
    cpuAffinityCores: cpuAffinityCores,
    epp: epp,
    perfOverlayLevel: perfOverlayLevel,
    enhancements: enhancements,
    customRunner: customRunner,
    customEnv: customEnv,
  );

  GamePerfProfile withEnhancement(String key, String value) => GamePerfProfile(
    enhancements: {key: value},
  ).over(this).withEnabled(enabled: enabled);

  /// Copie avec l'amélioration [key] retirée (revient à hériter).
  GamePerfProfile withoutEnhancement(String key) => GamePerfProfile(
    enabled: enabled,
    fpsLimit: fpsLimit,
    refreshRate: refreshRate,
    scalingMode: scalingMode,
    scalingFilter: scalingFilter,
    sharpness: sharpness,
    displayScalePercent: displayScalePercent,
    renderScalePercent: renderScalePercent,
    vramLimitMb: vramLimitMb,
    allowTearing: allowTearing,
    vrs: vrs,
    performanceProfile: performanceProfile,
    tdpWatts: tdpWatts,
    tdpBoostCapped: tdpBoostCapped,
    tdpSpptWatts: tdpSpptWatts,
    tdpFpptWatts: tdpFpptWatts,
    thermalLimitC: thermalLimitC,
    autoTdpEnabled: autoTdpEnabled,
    autoTdpMinWatts: autoTdpMinWatts,
    gpuClockMhz: gpuClockMhz,
    gpuClockMinMhz: gpuClockMinMhz,
    cpuBoost: cpuBoost,
    cpuMaxFreqMhz: cpuMaxFreqMhz,
    smtEnabled: smtEnabled,
    cpuCores: cpuCores,
    cpuAffinityCores: cpuAffinityCores,
    epp: epp,
    perfOverlayLevel: perfOverlayLevel,
    enhancements: Map.unmodifiable({...enhancements}..remove(key)),
    customRunner: customRunner,
    customEnv: customEnv,
  );

  /// Copie avec l'exécuteur personnalisé remplacé (trim, vide → `null`).
  GamePerfProfile withCustomRunner(String? runner) => GamePerfProfile(
    enabled: enabled,
    fpsLimit: fpsLimit,
    refreshRate: refreshRate,
    scalingMode: scalingMode,
    scalingFilter: scalingFilter,
    sharpness: sharpness,
    displayScalePercent: displayScalePercent,
    renderScalePercent: renderScalePercent,
    vramLimitMb: vramLimitMb,
    allowTearing: allowTearing,
    vrs: vrs,
    performanceProfile: performanceProfile,
    tdpWatts: tdpWatts,
    tdpBoostCapped: tdpBoostCapped,
    tdpSpptWatts: tdpSpptWatts,
    tdpFpptWatts: tdpFpptWatts,
    thermalLimitC: thermalLimitC,
    autoTdpEnabled: autoTdpEnabled,
    autoTdpMinWatts: autoTdpMinWatts,
    gpuClockMhz: gpuClockMhz,
    gpuClockMinMhz: gpuClockMinMhz,
    cpuBoost: cpuBoost,
    cpuMaxFreqMhz: cpuMaxFreqMhz,
    smtEnabled: smtEnabled,
    cpuCores: cpuCores,
    cpuAffinityCores: cpuAffinityCores,
    epp: epp,
    perfOverlayLevel: perfOverlayLevel,
    enhancements: enhancements,
    customRunner: _normalizeRunner(runner),
    customEnv: customEnv,
  );

  /// Copie avec les variables d'environnement personnalisées (clés valides
  /// uniquement, map figée).
  GamePerfProfile withCustomEnv(Map<String, String> env) => GamePerfProfile(
    enabled: enabled,
    fpsLimit: fpsLimit,
    refreshRate: refreshRate,
    scalingMode: scalingMode,
    scalingFilter: scalingFilter,
    sharpness: sharpness,
    displayScalePercent: displayScalePercent,
    renderScalePercent: renderScalePercent,
    vramLimitMb: vramLimitMb,
    allowTearing: allowTearing,
    vrs: vrs,
    performanceProfile: performanceProfile,
    tdpWatts: tdpWatts,
    tdpBoostCapped: tdpBoostCapped,
    tdpSpptWatts: tdpSpptWatts,
    tdpFpptWatts: tdpFpptWatts,
    thermalLimitC: thermalLimitC,
    autoTdpEnabled: autoTdpEnabled,
    autoTdpMinWatts: autoTdpMinWatts,
    gpuClockMhz: gpuClockMhz,
    gpuClockMinMhz: gpuClockMinMhz,
    cpuBoost: cpuBoost,
    cpuMaxFreqMhz: cpuMaxFreqMhz,
    smtEnabled: smtEnabled,
    cpuCores: cpuCores,
    cpuAffinityCores: cpuAffinityCores,
    epp: epp,
    perfOverlayLevel: perfOverlayLevel,
    enhancements: enhancements,
    customRunner: customRunner,
    customEnv: _sanitizeEnv(env),
  );

  Map<String, Object?> _fieldsJson() => {
    'enabled': enabled,
    for (final f in PerfField.values)
      if (valueOf(f) case final v?) f.name: v is Enum ? v.name : v,
  };

  Map<String, Object?> toJson() {
    final runner = _normalizeRunner(customRunner);
    final env = _sanitizeEnv(customEnv);
    return {
      ..._fieldsJson(),
      if (enhancements.isNotEmpty) 'enhancements': enhancements,
      if (runner != null) 'customRunner': runner,
      if (env.isNotEmpty) 'customEnv': env,
    };
  }

  /// Tolérant : un champ illisible redevient « hériter ».
  factory GamePerfProfile.fromJson(Map<Object?, Object?> json) {
    int? i(String k) => json[k] is int ? json[k]! as int : null;
    bool? b(String k) => json[k] is bool ? json[k]! as bool : null;
    T? e<T extends Enum>(String k, List<T> values) {
      final raw = json[k];
      for (final v in values) {
        if (v.name == raw) return v;
      }
      return null;
    }

    return GamePerfProfile(
      enabled: b('enabled') ?? true,
      fpsLimit: i('fpsLimit'),
      refreshRate: i('refreshRate'),
      scalingMode: e('scalingMode', ScalingMode.values),
      scalingFilter: e('scalingFilter', ScalingFilter.values),
      sharpness: i('sharpness'),
      displayScalePercent: i('displayScalePercent'),
      renderScalePercent: i('renderScalePercent'),
      vramLimitMb: i('vramLimitMb'),
      allowTearing: b('allowTearing'),
      vrs: e('vrs', VrsMode.values),
      performanceProfile: json['performanceProfile'] is String
          ? json['performanceProfile']! as String
          : null,
      tdpWatts: i('tdpWatts'),
      tdpBoostCapped: b('tdpBoostCapped'),
      tdpSpptWatts: i('tdpSpptWatts'),
      tdpFpptWatts: i('tdpFpptWatts'),
      thermalLimitC: i('thermalLimitC'),
      autoTdpEnabled: b('autoTdpEnabled'),
      autoTdpMinWatts: i('autoTdpMinWatts'),
      gpuClockMhz: i('gpuClockMhz'),
      gpuClockMinMhz: i('gpuClockMinMhz'),
      cpuBoost: b('cpuBoost'),
      cpuMaxFreqMhz: i('cpuMaxFreqMhz'),
      smtEnabled: b('smtEnabled'),
      cpuCores: i('cpuCores'),
      cpuAffinityCores: i('cpuAffinityCores'),
      epp: json['epp'] is String ? json['epp']! as String : null,
      perfOverlayLevel: e('perfOverlayLevel', PerfOverlayLevel.values),
      enhancements: {
        if (json['enhancements'] case final Map<Object?, Object?> stored)
          for (final MapEntry(:key, :value) in stored.entries)
            if (key is String && value is String) key: value,
      },
      customRunner: json['customRunner'] is String
          ? _normalizeRunner(json['customRunner']! as String)
          : null,
      customEnv: Map.unmodifiable({
        if (json['customEnv'] case final Map<Object?, Object?> stored)
          for (final MapEntry(:key, :value) in stored.entries)
            if (key is String && value is String && isValidEnvKey(key))
              key: value,
      }),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GamePerfProfile &&
      mapEquals(other._fieldsJson(), _fieldsJson()) &&
      mapEquals(other.enhancements, enhancements) &&
      _normalizeRunner(other.customRunner) == _normalizeRunner(customRunner) &&
      mapEquals(_sanitizeEnv(other.customEnv), _sanitizeEnv(customEnv));

  @override
  int get hashCode => Object.hash(
    Object.hashAll(_fieldsJson().values),
    Object.hashAllUnordered(
      enhancements.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    _normalizeRunner(customRunner),
    Object.hashAllUnordered(
      _sanitizeEnv(customEnv).entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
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

  /// Jamais modifiée en place : les copies et le store la figent.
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

  /// Alias lisible de [effectiveFor] : configuration unifiée résolue pour [appId].
  GamePerfProfile resolveConfigForGame(String appId) => effectiveFor(appId);

  PerfProfiles withGlobal(GamePerfProfile profile) =>
      PerfProfiles(global: profile, apps: apps);

  PerfProfiles withGlobalField(PerfField field, Object? value) =>
      withGlobal(global.withField(field, value));

  PerfProfiles withGlobalEnhancement(String key, String value) =>
      withGlobal(global.withEnhancement(key, value));

  PerfProfiles withApp(String appId, GamePerfProfile profile) => PerfProfiles(
    global: global,
    apps: Map.unmodifiable({...apps, appId: profile}),
  );

  PerfProfiles withGameField(String appId, PerfField field, Object? value) {
    final current = apps[appId] ?? GamePerfProfile.empty;
    return withApp(
      appId,
      current.withEnabled(enabled: true).withField(field, value),
    );
  }

  PerfProfiles withoutGameField(String appId, PerfField field) {
    final current = apps[appId];
    if (current == null) return this;
    return withApp(appId, current.withoutField(field));
  }

  PerfProfiles withGameEnhancement(String appId, String key, String value) {
    final current = apps[appId] ?? GamePerfProfile.empty;
    return withApp(
      appId,
      current.withEnabled(enabled: true).withEnhancement(key, value),
    );
  }

  PerfProfiles withoutGameEnhancement(String appId, String key) {
    final current = apps[appId];
    if (current == null) return this;
    return withApp(appId, current.withoutEnhancement(key));
  }

  /// « Réinitialiser sur le global ».
  PerfProfiles withoutApp(String appId) => PerfProfiles(
    global: global,
    apps: Map.unmodifiable({...apps}..remove(appId)),
  );

  @override
  bool operator ==(Object other) =>
      other is PerfProfiles &&
      other.global == global &&
      mapEquals(other.apps, apps);

  @override
  int get hashCode => Object.hash(
    global,
    Object.hashAllUnordered(
      apps.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}
