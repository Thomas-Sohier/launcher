// Applique le profil effectif d'un jeu via les ports (affichage, réglages
// rapides, overlay) et restaure le global au retour à l'accueil. Au mieux :
// un réglage refusé n'empêche pas les autres et ne bloque jamais le cycle de
// vie ; les échecs sont rendus à l'appelant.

import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

sealed class _ApplierMode {
  const _ApplierMode();
}

final class _Idle extends _ApplierMode {
  const _Idle();
}

final class _HomePowerSave extends _ApplierMode {
  const _HomePowerSave({
    required this.baseline,
    required this.touched,
    this.manualOverride = false,
  });

  final GamePerfProfile baseline;
  final Set<PerfField> touched;
  final bool manualOverride;
}

final class _GameActive extends _ApplierMode {
  const _GameActive({
    required this.appId,
    required this.baseline,
    required this.touched,
  });

  final String appId;
  final GamePerfProfile? baseline;
  final Set<PerfField> touched;
}

class PerfProfileApplier {
  PerfProfileApplier({
    required this.profiles,
    required this.display,
    required this.quick,
    required this.overlay,
    this.delay = Future<void>.delayed,
  });

  /// Transient refresh rate ceiling while on Home (no active foreground game).
  static const homeMaxRefreshRate = 60;

  /// Transient TDP ceiling (W) while on Home (clamped to hardware range).
  static const homeIdleTdpWatts = 8;

  final Future<PerfProfiles> Function() profiles;
  final DisplayPerfPort display;
  final QuickSettingsPort quick;
  final PerfOverlayPort overlay;
  final Delay delay;

  _ApplierMode _mode = const _Idle();

  /// Identifiant du jeu dont le profil est en place, nul sinon.
  String? get appliedId => switch (_mode) {
    _GameActive(:final appId) => appId,
    _Idle() || _HomePowerSave() => null,
  };

  /// True while transient Home power-save is active.
  bool get isHomePowerSave => _mode is _HomePowerSave;

  /// True if the user manually tweaked a perf setting during this Home visit.
  bool get isHomeOverridden => switch (_mode) {
    _HomePowerSave(:final manualOverride) => manualOverride,
    _Idle() || _GameActive() => false,
  };

  Future<Object?> _tail = Future.value();

  /// Les passages se suivent : un `restore` lancé pendant un `apply` attend.
  Future<List<PerfField>> _serial(Future<List<PerfField>> Function() job) {
    final run = _tail.then((_) => job());
    _tail = run.then<Object?>((_) => null, onError: (_) => null);
    return run;
  }

  /// Applique le profil effectif de [appId] ; sans effet si déjà en place.
  /// Renvoie les réglages en échec.
  Future<List<PerfField>> apply(String appId) => _serial(() => _apply(appId));

  /// Remet le global (ou l'état initial pour les champs qu'il ne fixe pas).
  Future<List<PerfField>> restore() => _serial(_restore);

  /// Applies transient runtime power-save while on Home (60 Hz + low TDP),
  /// without modifying the user's saved default profile.
  /// No-op while already in Home power-save so manual Home tweaks are never
  /// fought until the next Home return.
  Future<List<PerfField>> enterHome() => _serial(_enterHome);

  /// Le menu rapide va modifier des réglages pendant [appId] : retient l'état
  /// d'avant pour que la fermeture du jeu le rétablisse. Sans effet si le
  /// profil du jeu est déjà en place.
  Future<void> begin(String appId) => _serial(() async {
    if (_mode is _HomePowerSave) await _restore();
    if (_mode is! _GameActive) {
      _mode = _GameActive(
        appId: appId,
        baseline: await _readBaseline(),
        touched: const {},
      );
      Log.perf.info(
        'quick menu opened over "$appId": baseline kept for restore',
      );
    }
    return const <PerfField>[];
  });

  /// Un réglage de [field] vient d'être écrit à la main : en jeu il sera
  /// rétabli à la fermeture ; sur l'accueil il empêche l'économie d'énergie de
  /// reprendre la main sur ce réglage pendant cette visite.
  void markTouched(PerfField field) {
    switch (_mode) {
      case _GameActive(:final appId, :final baseline, :final touched):
        _mode = _GameActive(
          appId: appId,
          baseline: baseline,
          touched: {...touched, field},
        );
      case _HomePowerSave(:final baseline, :final touched):
        final dropped = field == PerfField.performanceProfile
            ? const {PerfField.performanceProfile, PerfField.tdpWatts}
            : {field};
        _mode = _HomePowerSave(
          baseline: baseline,
          touched: touched.difference(dropped),
          manualOverride: true,
        );
        Log.perf.info('home power-save: manual override on ${field.name}');
      case _Idle():
        break;
    }
  }

  Future<List<PerfField>> _apply(String appId) async {
    if (appliedId == appId) return const [];
    final all = await profiles();
    // Un autre jeu ou l'économie d'énergie d'accueil en place : repartir
    // d'abord du global / de l'état d'avant.
    if (_mode is! _Idle) await _restore();
    final effective = all.effectiveFor(appId);
    if (effective.isEmpty) {
      Log.perf.fine('no perf profile for "$appId"');
      return const [];
    }
    Log.perf.info(
      'applying profile for "$appId": ${effective.fields.map((f) => f.name).join(', ')}',
    );
    final touched = effective.fields;
    _mode = _GameActive(
      appId: appId,
      baseline: await _readBaseline(),
      touched: touched,
    );
    return _write(effective, touched);
  }

  Future<List<PerfField>> _restore() async {
    switch (_mode) {
      case _Idle():
        return const [];
      case _GameActive(:final appId, :final baseline, :final touched):
        Log.perf.info(
          'restoring global profile after "$appId" '
          '(touched: ${touched.map((f) => f.name).join(', ')})',
        );
        _mode = const _Idle();
        if (baseline == null) return const [];
        final target = (await profiles()).activeGlobal.over(baseline);
        return _write(target, touched);
      case _HomePowerSave(:final baseline, :final touched):
        Log.perf.info(
          'restoring profile after home power-save '
          '(touched: ${touched.map((f) => f.name).join(', ')})',
        );
        _mode = const _Idle();
        if (touched.isEmpty) return const [];
        final target = (await profiles()).activeGlobal.over(baseline);
        return _write(target, touched);
    }
  }

  Future<List<PerfField>> _enterHome() async {
    if (_mode is _HomePowerSave) return const [];
    if (_mode is _GameActive) await _restore();

    DisplayPerfState d = DisplayPerfState.unavailable;
    QuickSettings q = QuickSettings.unavailable;
    try {
      d = await display.read();
    } on Object catch (e) {
      Log.perf.warning('home power-save: display unreadable', e);
    }
    try {
      q = await quick.read();
    } on Object catch (e) {
      Log.perf.warning('home power-save: quick settings unreadable', e);
    }

    final baseline = GamePerfProfile(
      fpsLimit: d.fpsLimit,
      refreshRate: d.refreshRate,
      scalingMode: d.scalingMode,
      scalingFilter: d.scalingFilter,
      sharpness: d.sharpness,
      allowTearing: d.allowTearing,
      vrs: d.vrs,
      performanceProfile: q.profile,
      tdpWatts: q.tdp?.current,
    );

    final touched = <PerfField>{};
    final failed = <PerfField>[];

    // 1. Cap refresh rate to 60 Hz when supported and currently above 60 Hz.
    // Under Gamescope (--custom-refresh-rates 60,144), GAMESCOPE_DYNAMIC_REFRESH
    // alone does not lower the panel from 144 Hz while GAMESCOPE_FPS_LIMIT is
    // unlimited (0), so we also cap fpsLimit to 60 and restore both on game start.
    if (await _shouldCapHomeRefreshRate(d)) {
      try {
        await display.setRefreshRate(homeMaxRefreshRate);
        touched.add(PerfField.refreshRate);
        Log.perf.info('home power-save: set refreshRate = $homeMaxRefreshRate');
      } on Object catch (e) {
        Log.perf.warning(
          'home power-save: set refreshRate = $homeMaxRefreshRate failed',
          e,
        );
        failed.add(PerfField.refreshRate);
      }
      if (d.fpsLimit == 0 ||
          (d.fpsLimit != null && d.fpsLimit! > homeMaxRefreshRate)) {
        try {
          await display.setFpsLimit(homeMaxRefreshRate);
          touched.add(PerfField.fpsLimit);
          Log.perf.info('home power-save: set fpsLimit = $homeMaxRefreshRate');
        } on Object catch (e) {
          Log.perf.warning(
            'home power-save: set fpsLimit = $homeMaxRefreshRate failed',
            e,
          );
          failed.add(PerfField.fpsLimit);
        }
      }
    }

    // 2. Cap TDP to low idle ceiling when TDP control is supported.
    final tdpApplied = await _applyHomeTdp(q, failed);
    touched.addAll(tdpApplied);

    if (touched.isNotEmpty) {
      _mode = _HomePowerSave(baseline: baseline, touched: touched);
    }
    return failed;
  }

  Future<bool> _shouldCapHomeRefreshRate(DisplayPerfState d) async {
    if (d.screenRates.isNotEmpty) {
      if (!d.screenRates.contains(homeMaxRefreshRate)) return false;
      final current = d.refreshRate;
      if (current != null && current > 0) {
        return current > homeMaxRefreshRate;
      }
      int? active;
      try {
        active = await display.readActiveRate();
      } on Object catch (e) {
        Log.perf.warning('home power-save: active refresh rate unreadable', e);
      }
      return active == null || active > homeMaxRefreshRate;
    }
    return d.refreshRate != null && d.refreshRate! > homeMaxRefreshRate;
  }

  Future<Set<PerfField>> _applyHomeTdp(
    QuickSettings q,
    List<PerfField> failed,
  ) async {
    final currentProfile = q.profile;
    if (currentProfile == null || q.profiles.isEmpty) return const {};

    // Already in custom profile with exposed TDP range.
    if (currentProfile == customProfile) {
      final range = q.tdp;
      if (range == null) return const {};
      final target = range.withCurrent(homeIdleTdpWatts).current;
      if (range.current <= target) return const {};
      try {
        await quick.setTdp(target);
        Log.perf.info('home power-save: set tdpWatts = $target');
        return const {PerfField.tdpWatts};
      } on Object catch (e) {
        Log.perf.warning('home power-save: set tdpWatts = $target failed', e);
        failed.add(PerfField.tdpWatts);
        return const {};
      }
    }

    // Respect an already low-power profile.
    if (currentProfile == 'low-power' || !q.profiles.contains(customProfile)) {
      return const {};
    }

    // Switch transiently to custom to apply the idle TDP ceiling.
    try {
      await quick.setPerformanceProfile(customProfile);
    } on Object catch (e) {
      Log.perf.warning('home power-save: switch to $customProfile failed', e);
      failed.add(PerfField.performanceProfile);
      return const {};
    }

    final range = await waitForTdp(quick, delay);
    if (range == null) {
      Log.perf.warning(
        'home power-save: TDP range unavailable, restoring $currentProfile',
      );
      await _rollbackProfile(currentProfile);
      failed.add(PerfField.tdpWatts);
      return const {};
    }

    final target = range.withCurrent(homeIdleTdpWatts).current;
    if (range.current <= target) {
      await _rollbackProfile(currentProfile);
      return const {};
    }

    try {
      await quick.setTdp(target);
      Log.perf.info(
        'home power-save: set performanceProfile = $customProfile, tdpWatts = $target',
      );
      return const {PerfField.performanceProfile, PerfField.tdpWatts};
    } on Object catch (e) {
      Log.perf.warning('home power-save: set tdpWatts = $target failed', e);
      await _rollbackProfile(currentProfile);
      failed.add(PerfField.tdpWatts);
      return const {};
    }
  }

  Future<void> _rollbackProfile(String previous) async {
    try {
      await quick.setPerformanceProfile(previous);
    } on Object catch (e) {
      Log.perf.warning('home power-save: rollback to $previous failed', e);
    }
  }

  Future<GamePerfProfile> _readBaseline() async {
    DisplayPerfState d = DisplayPerfState.unavailable;
    QuickSettings q = QuickSettings.unavailable;
    PerfOverlayLevel? o;
    try {
      d = await display.read();
    } on Object catch (e) {
      // Illisible : ces champs ne seront pas restaurés.
      Log.perf.warning('baseline: display unreadable', e);
    }
    try {
      q = await quick.read();
    } on Object catch (e) {
      Log.perf.warning('baseline: quick settings unreadable', e);
    }
    try {
      o = overlay.isAvailable ? await overlay.read() : null;
    } on Object catch (e) {
      Log.perf.warning('baseline: perf overlay unreadable', e);
    }
    return GamePerfProfile(
      fpsLimit: d.fpsLimit,
      refreshRate: d.refreshRate,
      scalingMode: d.scalingMode,
      scalingFilter: d.scalingFilter,
      sharpness: d.sharpness,
      allowTearing: d.allowTearing,
      vrs: d.vrs,
      performanceProfile: q.profile,
      tdpWatts: q.tdp?.current,
      perfOverlayLevel: o,
    );
  }

  Future<String?> _currentProfile() async {
    try {
      return (await quick.read()).profile;
    } on Object catch (e) {
      Log.perf.warning('performance profile unreadable', e);
      return null;
    }
  }

  /// Écrit les champs de [fields] présents dans [profile], le profil de
  /// puissance avant le TDP (qui n'existe qu'en `custom`). Le TDP et la
  /// fréquence GPU viennent d'un fichier : ils sont ramenés dans la plage de la
  /// machine, et ne sont pas écrits quand elle est inconnue.
  Future<List<PerfField>> _write(
    GamePerfProfile profile,
    Set<PerfField> fields,
  ) async {
    final failed = <PerfField>[];
    Future<void> set(PerfField f, Future<void> Function(Object v) w) async {
      final v = profile.valueOf(f);
      if (v == null || !fields.contains(f)) return;
      try {
        await w(v);
        Log.perf.info('set ${f.name} = $v');
      } on Object catch (e) {
        Log.perf.warning('set ${f.name} = $v failed', e);
        failed.add(f);
      }
    }

    await set(
      PerfField.performanceProfile,
      (v) => quick.setPerformanceProfile(v as String),
    );
    // Le TDP ne s'écrit que dans le profil `custom`, où son interface peut
    // arriver un peu en retard.
    if (fields.contains(PerfField.tdpWatts) && profile.tdpWatts != null) {
      final wanted =
          fields.contains(PerfField.performanceProfile) &&
              !failed.contains(PerfField.performanceProfile)
          ? profile.performanceProfile
          : null;
      if ((wanted ?? await _currentProfile()) == customProfile) {
        await set(PerfField.tdpWatts, (v) async {
          final range = await waitForTdp(quick, delay);
          if (range == null) throw StateError('no TDP range');
          await quick.setTdp(range.withCurrent(v as int).current);
        });
      }
    }
    if (fields.contains(PerfField.gpuClockMhz) && profile.gpuClockMhz == null) {
      // Restauration : le global ne fixe rien, le pilote reprend la main.
      try {
        await quick.setGpuClock(null);
        Log.perf.info('set gpuClockMhz = auto');
      } on Object catch (e) {
        Log.perf.warning('set gpuClockMhz = auto failed', e);
        failed.add(PerfField.gpuClockMhz);
      }
    }
    await set(PerfField.gpuClockMhz, (v) async {
      final range = (await quick.read()).gpuClock;
      if (range == null) throw StateError('no GPU clock range');
      await quick.setGpuClock((v as int).clamp(range.min, range.max));
    });
    await set(PerfField.fpsLimit, (v) => display.setFpsLimit(v as int));
    await set(PerfField.refreshRate, (v) => display.setRefreshRate(v as int));
    await set(
      PerfField.scalingMode,
      (v) => display.setScalingMode(v as ScalingMode),
    );
    await set(
      PerfField.scalingFilter,
      (v) => display.setScalingFilter(v as ScalingFilter),
    );
    await set(PerfField.sharpness, (v) => display.setSharpness(v as int));
    await set(
      PerfField.allowTearing,
      (v) => display.setAllowTearing(allow: v as bool),
    );
    await set(PerfField.vrs, (v) => display.setVrs(v as VrsMode));
    await set(
      PerfField.perfOverlayLevel,
      (v) => overlay.set(v as PerfOverlayLevel),
    );
    return failed;
  }
}
