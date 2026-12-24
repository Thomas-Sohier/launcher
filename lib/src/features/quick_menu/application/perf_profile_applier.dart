// Applique le profil effectif d'un jeu via les ports (affichage, réglages
// rapides, overlay) et restaure le global au retour à l'accueil. Au mieux :
// un réglage refusé n'empêche pas les autres et ne bloque jamais le cycle de
// vie ; les échecs sont rendus à l'appelant.

import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/epp_port.dart';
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

typedef _EcoCap = ({int tdpWatts, int fpsLimit, int refreshRate});
typedef _PowerSourceTarget = ({int tdpWatts, int refreshRate});

typedef _TdpCapResult = ({
  Set<PerfField> fields,
  String? previousProfile,
  int? previousTdp,
});

final class _GameActive extends _ApplierMode {
  const _GameActive({
    required this.appId,
    required this.baseline,
    required this.touched,
    this.powerSourceBaseline,
    this.powerSourceTouched = const {},
    this.powerSourceApplied = false,
    this.ecoBaseline,
    this.ecoTouched = const {},
    this.ecoApplied = false,
    this.preEcoEpp,
  });

  final String appId;
  final GamePerfProfile? baseline;
  final Set<PerfField> touched;
  final GamePerfProfile? powerSourceBaseline;
  final Set<PerfField> powerSourceTouched;
  final bool powerSourceApplied;
  final GamePerfProfile? ecoBaseline;
  final Set<PerfField> ecoTouched;
  final bool ecoApplied;
  final String? preEcoEpp;
}

class PerfProfileApplier {
  PerfProfileApplier({
    required this.profiles,
    required this.display,
    required this.quick,
    required this.overlay,
    this.epp,
    this.delay = Future<void>.delayed,
  });

  /// Transient refresh rate ceiling while on Home (no active foreground game).
  static const homeMaxRefreshRate = 60;

  /// Transient TDP ceiling (W) while on Home (clamped to hardware range).
  static const homeIdleTdpWatts = 8;

  static const _powerSourceOverrideFields = {
    PerfField.tdpWatts,
    PerfField.performanceProfile,
    PerfField.fpsLimit,
    PerfField.refreshRate,
  };

  static const _ecoOverrideFields = {
    ..._powerSourceOverrideFields,
    PerfField.epp,
  };

  final Future<PerfProfiles> Function() profiles;
  final DisplayPerfPort display;
  final QuickSettingsPort quick;
  final PerfOverlayPort overlay;
  final EppPort? epp;
  final Delay delay;

  /// Invoked when the user manually touches a capped field while eco cap is
  /// active.
  void Function()? onEcoManualOverride;

  /// Invoked when the user manually touches a managed field while an automatic
  /// AC/Battery power-source profile is active.
  void Function()? onPowerSourceManualOverride;

  _ApplierMode _mode = const _Idle();
  _EcoCap? _ecoCap;
  _PowerSourceTarget? _powerSourceTarget;

  /// Identifiant du jeu dont le profil est en place, nul sinon.
  String? get appliedId => switch (_mode) {
    _GameActive(:final appId) => appId,
    _Idle() || _HomePowerSave() => null,
  };

  /// True while transient Home power-save is active.
  bool get isHomePowerSave => _mode is _HomePowerSave;

  /// True while an automatic Battery Eco cap is registered.
  bool get isEcoCapActive => _ecoCap != null;

  /// True while an automatic AC/Battery power-source profile is registered.
  bool get isPowerSourceProfileActive => _powerSourceTarget != null;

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

  /// Applies the saved global profile on startup (CPU boost, SMT, CPU cores,
  /// EPP, GPU clock, scaling/overlay…) so kernel-reset settings survive reboot.
  /// Retries briefly on cold-boot D-Bus races (PowerStation / steamos-manager).
  Future<List<PerfField>> applyGlobalOnStartup({
    List<Duration> retryDelays = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
    ],
  }) => _serial(() => _applyGlobalOnStartup(retryDelays));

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

  /// Applies a non-destructive transient eco cap on top of the active game
  /// profile, never raising fields that are already more economical and never
  /// mutating saved [PerfProfiles].
  ///
  /// When called outside a game (Home / Idle), remembers the cap so it is
  /// applied right after the next game's profile in [apply].
  Future<List<PerfField>> applyEcoCap({
    required int tdpWatts,
    required int fpsLimit,
    int refreshRate = 60,
  }) => _serial(
    () => _applyEcoCap((
      tdpWatts: tdpWatts,
      fpsLimit: fpsLimit,
      refreshRate: refreshRate,
    )),
  );

  /// Removes the transient eco cap and restores the pre-eco baseline for any
  /// fields that eco cap lowered while a game is active.
  Future<List<PerfField>> clearEcoCap() => _serial(_clearEcoCap);

  /// Applies a non-destructive transient AC/Battery profile on top of the
  /// active game profile (below Eco Max and manual override in priority).
  /// Never mutates saved [PerfProfiles].
  Future<List<PerfField>> applyPowerSourceProfile({
    required int tdpWatts,
    required int refreshRate,
  }) => _serial(
    () =>
        _applyPowerSourceTarget((tdpWatts: tdpWatts, refreshRate: refreshRate)),
  );

  /// Removes the transient AC/Battery profile and restores the pre-profile
  /// baseline when a game is active and Eco Max is not overriding it.
  Future<List<PerfField>> clearPowerSourceProfile() =>
      _serial(_clearPowerSourceProfile);

  /// Un réglage de [field] vient d'être écrit à la main : en jeu il sera
  /// rétabli à la fermeture ; sur l'accueil il empêche l'économie d'énergie de
  /// reprendre la main sur ce réglage pendant cette visite.
  void markTouched(PerfField field) {
    switch (_mode) {
      case _GameActive():
        final active = _mode as _GameActive;
        final overrideEco =
            _ecoCap != null && _ecoOverrideFields.contains(field);
        final overridePowerSource =
            _powerSourceTarget != null &&
            _powerSourceOverrideFields.contains(field);
        if (overrideEco) {
          _ecoCap = null;
          Log.perf.info('battery eco: manual override on ${field.name}');
        }
        if (overridePowerSource) {
          _powerSourceTarget = null;
          Log.perf.info(
            'power source profile: manual override on ${field.name}',
          );
        }
        _mode = _GameActive(
          appId: active.appId,
          baseline: active.baseline,
          touched: {...active.touched, field},
          powerSourceBaseline: overridePowerSource
              ? null
              : active.powerSourceBaseline,
          powerSourceTouched: overridePowerSource
              ? const {}
              : active.powerSourceTouched,
          powerSourceApplied: !overridePowerSource && active.powerSourceApplied,
          ecoBaseline: overrideEco ? null : active.ecoBaseline,
          ecoTouched: overrideEco ? const {} : active.ecoTouched,
          ecoApplied: !overrideEco && active.ecoApplied,
          preEcoEpp: overrideEco ? null : active.preEcoEpp,
        );
        if (overrideEco) onEcoManualOverride?.call();
        if (overridePowerSource) onPowerSourceManualOverride?.call();
      case _HomePowerSave(:final baseline, :final touched):
        final overridePowerSource =
            _powerSourceTarget != null &&
            _powerSourceOverrideFields.contains(field);
        if (overridePowerSource) {
          _powerSourceTarget = null;
          Log.perf.info(
            'power source profile: manual override on ${field.name}',
          );
        }
        final dropped = field == PerfField.performanceProfile
            ? const {PerfField.performanceProfile, PerfField.tdpWatts}
            : {field};
        _mode = _HomePowerSave(
          baseline: baseline,
          touched: touched.difference(dropped),
          manualOverride: true,
        );
        Log.perf.info('home power-save: manual override on ${field.name}');
        if (overridePowerSource) onPowerSourceManualOverride?.call();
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
    final cap = _ecoCap;
    final powerSource = _powerSourceTarget;
    if (effective.isEmpty && cap == null && powerSource == null) {
      Log.perf.fine('no perf profile for "$appId"');
      return const [];
    }
    final failed = <PerfField>[];
    if (!effective.isEmpty) {
      Log.perf.info(
        'applying profile for "$appId": ${effective.fields.map((f) => f.name).join(', ')}',
      );
      final touched = effective.fields;
      _mode = _GameActive(
        appId: appId,
        baseline: await _readBaseline(),
        touched: touched,
      );
      failed.addAll(await _write(effective, touched));
    } else {
      _mode = _GameActive(
        appId: appId,
        baseline: await _readBaseline(),
        touched: const {},
      );
    }
    if (cap != null) {
      failed.addAll(await _applyEcoCapToActive(cap));
    } else if (powerSource != null) {
      failed.addAll(await _applyPowerSourceToActive(powerSource));
    }
    return failed;
  }

  Future<List<PerfField>> _applyPowerSourceTarget(
    _PowerSourceTarget target,
  ) async {
    if (_powerSourceTarget == target &&
        _mode is _GameActive &&
        (_mode as _GameActive).powerSourceApplied) {
      return const [];
    }
    _powerSourceTarget = target;
    if (_mode is! _GameActive) return const [];
    // Eco Max has higher priority than AC/Battery profile.
    if (_ecoCap != null) return const [];
    return _applyPowerSourceToActive(target);
  }

  Future<List<PerfField>> _applyPowerSourceToActive(
    _PowerSourceTarget target,
  ) async {
    final active = _mode as _GameActive;
    if (active.powerSourceBaseline != null &&
        active.powerSourceTouched.isNotEmpty) {
      await _write(active.powerSourceBaseline!, active.powerSourceTouched);
    }
    _mode = _GameActive(
      appId: active.appId,
      baseline: active.baseline,
      touched: active.touched,
      ecoBaseline: active.ecoBaseline,
      ecoTouched: active.ecoTouched,
      ecoApplied: active.ecoApplied,
      preEcoEpp: active.preEcoEpp,
    );

    DisplayPerfState d = DisplayPerfState.unavailable;
    QuickSettings q = QuickSettings.unavailable;
    try {
      d = await display.read();
    } on Object catch (e) {
      Log.perf.warning('power source profile: display unreadable', e);
    }
    try {
      q = await quick.read();
    } on Object catch (e) {
      Log.perf.warning('power source profile: quick settings unreadable', e);
    }

    final psTouched = <PerfField>{};
    final failed = <PerfField>[];
    int? preRefreshRate;
    String? preProfile;
    int? preTdp;

    // 1. Set target refresh rate when supported and different from current.
    final rateSupported =
        d.screenRates.isEmpty || d.screenRates.contains(target.refreshRate);
    if (rateSupported &&
        d.refreshRate != null &&
        d.refreshRate != target.refreshRate) {
      try {
        await display.setRefreshRate(target.refreshRate);
        preRefreshRate = d.refreshRate;
        psTouched.add(PerfField.refreshRate);
        Log.perf.info(
          'power source profile: set refreshRate = ${target.refreshRate}',
        );
      } on Object catch (e) {
        Log.perf.warning(
          'power source profile: set refreshRate = ${target.refreshRate} failed',
          e,
        );
        failed.add(PerfField.refreshRate);
      }
    }

    // 2. Set target TDP (clamped to hardware range).
    final tdp = await _applyTdpTarget(
      q,
      target.tdpWatts,
      failed,
      tag: 'power source profile',
    );
    if (tdp.fields.isNotEmpty) {
      preProfile = tdp.previousProfile;
      preTdp = tdp.previousTdp;
      psTouched.addAll(tdp.fields);
    }

    final prePs = psTouched.isEmpty
        ? null
        : GamePerfProfile(
            refreshRate: preRefreshRate,
            performanceProfile: preProfile,
            tdpWatts: preTdp,
          );
    _mode = _GameActive(
      appId: active.appId,
      baseline: active.baseline,
      touched: {...active.touched, ...psTouched},
      powerSourceBaseline: prePs,
      powerSourceTouched: psTouched,
      powerSourceApplied: true,
      ecoBaseline: active.ecoBaseline,
      ecoTouched: active.ecoTouched,
      ecoApplied: active.ecoApplied,
      preEcoEpp: active.preEcoEpp,
    );
    return failed;
  }

  Future<List<PerfField>> _clearPowerSourceProfile() async {
    _powerSourceTarget = null;
    switch (_mode) {
      case _GameActive(
        :final appId,
        :final baseline,
        :final touched,
        :final powerSourceBaseline,
        :final powerSourceTouched,
        :final ecoBaseline,
        :final ecoTouched,
        :final ecoApplied,
        :final preEcoEpp,
      ):
        _mode = _GameActive(
          appId: appId,
          baseline: baseline,
          touched: touched,
          ecoBaseline: ecoBaseline,
          ecoTouched: ecoTouched,
          ecoApplied: ecoApplied,
          preEcoEpp: preEcoEpp,
        );
        if (_ecoCap != null) return const [];
        if (powerSourceBaseline == null || powerSourceTouched.isEmpty) {
          return const [];
        }
        Log.perf.info(
          'power source profile: restoring fields '
          '(${powerSourceTouched.map((f) => f.name).join(', ')})',
        );
        return _write(powerSourceBaseline, powerSourceTouched);
      case _Idle() || _HomePowerSave():
        return const [];
    }
  }

  Future<List<PerfField>> _applyEcoCap(_EcoCap cap) async {
    if (_ecoCap == cap &&
        _mode is _GameActive &&
        (_mode as _GameActive).ecoApplied) {
      return const [];
    }
    _ecoCap = cap;
    if (_mode is! _GameActive) return const [];
    return _applyEcoCapToActive(cap);
  }

  Future<List<PerfField>> _applyEcoCapToActive(_EcoCap cap) async {
    final active = _mode as _GameActive;
    if (active.ecoBaseline != null && active.ecoTouched.isNotEmpty) {
      await _write(active.ecoBaseline!, active.ecoTouched);
    }
    if (active.preEcoEpp != null) {
      await _restoreEpp(active.preEcoEpp!);
    }
    _mode = _GameActive(
      appId: active.appId,
      baseline: active.baseline,
      touched: active.touched,
      powerSourceBaseline: active.powerSourceBaseline,
      powerSourceTouched: active.powerSourceTouched,
      powerSourceApplied: active.powerSourceApplied,
    );

    DisplayPerfState d = DisplayPerfState.unavailable;
    QuickSettings q = QuickSettings.unavailable;
    try {
      d = await display.read();
    } on Object catch (e) {
      Log.perf.warning('battery eco: display unreadable', e);
    }
    try {
      q = await quick.read();
    } on Object catch (e) {
      Log.perf.warning('battery eco: quick settings unreadable', e);
    }

    final ecoTouched = <PerfField>{};
    final failed = <PerfField>[];
    int? preEcoRefreshRate;
    int? preEcoFpsLimit;
    String? preEcoProfile;
    int? preEcoTdp;
    String? preEcoEpp;

    // 1. Cap refresh rate when supported and currently higher.
    if (await _shouldCapRefreshRate(d, cap.refreshRate)) {
      try {
        await display.setRefreshRate(cap.refreshRate);
        preEcoRefreshRate = d.refreshRate;
        ecoTouched.add(PerfField.refreshRate);
        Log.perf.info('battery eco: set refreshRate = ${cap.refreshRate}');
      } on Object catch (e) {
        Log.perf.warning(
          'battery eco: set refreshRate = ${cap.refreshRate} failed',
          e,
        );
        failed.add(PerfField.refreshRate);
      }
    }

    // 2. Cap FPS limit (0 means unlimited, so lower it to cap.fpsLimit).
    if (d.fpsLimit == 0 || (d.fpsLimit != null && d.fpsLimit! > cap.fpsLimit)) {
      try {
        await display.setFpsLimit(cap.fpsLimit);
        preEcoFpsLimit = d.fpsLimit;
        ecoTouched.add(PerfField.fpsLimit);
        Log.perf.info('battery eco: set fpsLimit = ${cap.fpsLimit}');
      } on Object catch (e) {
        Log.perf.warning(
          'battery eco: set fpsLimit = ${cap.fpsLimit} failed',
          e,
        );
        failed.add(PerfField.fpsLimit);
      }
    }

    // 3. Cap TDP without raising an already more economical value.
    final tdp = await _applyTdpCap(q, cap.tdpWatts, failed, tag: 'battery eco');
    if (tdp.fields.isNotEmpty) {
      preEcoProfile = tdp.previousProfile;
      preEcoTdp = tdp.previousTdp;
      ecoTouched.addAll(tdp.fields);
    }

    // 4. Couple CPU EPP to 'power' when supported and available.
    final eppPort = epp;
    if (eppPort != null && eppPort.isAvailable()) {
      try {
        final available = await eppPort.availablePreferences();
        final current = await eppPort.read();
        if (available.contains('power') &&
            current != null &&
            current != 'power') {
          await eppPort.setPreference('power');
          preEcoEpp = current;
          Log.perf.info('battery eco: set epp = power (was $current)');
        }
      } on EppException catch (e) {
        Log.perf.warning('battery eco: epp update failed', e);
      } on Object catch (e) {
        Log.perf.warning('battery eco: epp update failed', e);
      }
    }

    final preEco = ecoTouched.isEmpty
        ? null
        : GamePerfProfile(
            refreshRate: preEcoRefreshRate,
            fpsLimit: preEcoFpsLimit,
            performanceProfile: preEcoProfile,
            tdpWatts: preEcoTdp,
          );
    _mode = _GameActive(
      appId: active.appId,
      baseline: active.baseline,
      touched: {...active.touched, ...ecoTouched},
      powerSourceBaseline: active.powerSourceBaseline,
      powerSourceTouched: active.powerSourceTouched,
      powerSourceApplied: active.powerSourceApplied,
      ecoBaseline: preEco,
      ecoTouched: ecoTouched,
      ecoApplied: true,
      preEcoEpp: preEcoEpp,
    );
    return failed;
  }

  Future<void> _restoreEpp(String pref) async {
    final eppPort = epp;
    if (eppPort == null || !eppPort.isAvailable()) return;
    try {
      await eppPort.setPreference(pref);
      Log.perf.info('battery eco: restored epp = $pref');
    } on EppException catch (e) {
      Log.perf.warning('battery eco: restore epp = $pref failed', e);
    } on Object catch (e) {
      Log.perf.warning('battery eco: restore epp = $pref failed', e);
    }
  }

  Future<List<PerfField>> _clearEcoCap() async {
    _ecoCap = null;
    switch (_mode) {
      case _GameActive(
        :final appId,
        :final baseline,
        :final touched,
        :final powerSourceBaseline,
        :final powerSourceTouched,
        :final powerSourceApplied,
        :final ecoBaseline,
        :final ecoTouched,
        :final preEcoEpp,
      ):
        _mode = _GameActive(
          appId: appId,
          baseline: baseline,
          touched: touched,
          powerSourceBaseline: powerSourceBaseline,
          powerSourceTouched: powerSourceTouched,
          powerSourceApplied: powerSourceApplied,
        );
        if (preEcoEpp != null) {
          await _restoreEpp(preEcoEpp);
        }
        final failed = <PerfField>[];
        if (ecoBaseline != null && ecoTouched.isNotEmpty) {
          Log.perf.info(
            'battery eco: restoring pre-eco fields '
            '(${ecoTouched.map((f) => f.name).join(', ')})',
          );
          failed.addAll(await _write(ecoBaseline, ecoTouched));
        }
        final powerSource = _powerSourceTarget;
        if (powerSource != null && !powerSourceApplied) {
          failed.addAll(await _applyPowerSourceToActive(powerSource));
        }
        return failed;
      case _Idle() || _HomePowerSave():
        return const [];
    }
  }

  Future<List<PerfField>> _restore() async {
    switch (_mode) {
      case _Idle():
        return const [];
      case _GameActive(
        :final appId,
        :final baseline,
        :final touched,
        :final preEcoEpp,
      ):
        Log.perf.info(
          'restoring global profile after "$appId" '
          '(touched: ${touched.map((f) => f.name).join(', ')})',
        );
        _mode = const _Idle();
        if (baseline == null) {
          if (preEcoEpp != null) await _restoreEpp(preEcoEpp);
          return const [];
        }
        final target = (await profiles()).activeGlobal.over(baseline);
        if (preEcoEpp != null &&
            (!touched.contains(PerfField.epp) || target.epp == null)) {
          await _restoreEpp(preEcoEpp);
        }
        return _write(target, touched);
      case _HomePowerSave(:final baseline, :final touched):
        Log.perf.info(
          'restoring profile after home power-save '
          '(touched: ${touched.map((f) => f.name).join(', ')})',
        );
        _mode = const _Idle();
        if (touched.isEmpty) return const [];
        var target = (await profiles()).activeGlobal.over(baseline);
        // Under gamescope 3.17, writing 0 to GAMESCOPE_DYNAMIC_REFRESH does
        // not always raise the panel back from 60 Hz to 144 Hz. Explicitly
        // push the highest supported refresh rate when targeting unlimited or
        // > 60 FPS with a dynamic/unset baseline.
        if (touched.contains(PerfField.refreshRate) &&
            (target.refreshRate == null || target.refreshRate == 0)) {
          final fps = target.fpsLimit;
          if (fps == null || fps == 0 || fps > homeMaxRefreshRate) {
            try {
              final d = await display.read();
              if (d.screenRates.isNotEmpty) {
                final maxHz = d.screenRates.reduce((a, b) => a > b ? a : b);
                target = target.withField(PerfField.refreshRate, maxHz);
              }
            } on Object catch (e) {
              Log.perf.warning(
                'home power-save: display unreadable on restore',
                e,
              );
            }
          }
        }
        return _write(target, touched);
    }
  }

  Future<List<PerfField>> _applyGlobalOnStartup(
    List<Duration> retryDelays,
  ) async {
    if (_mode is _GameActive) return const [];
    final global = (await profiles()).activeGlobal;
    if (global.isEmpty) return const [];
    // Skip fields that transient home power-save is about to cap immediately
    // after, unless the global profile is already more economical than the
    // home idle cap.
    final fields = global.fields.where((f) {
      return switch (f) {
        PerfField.fpsLimit =>
          global.fpsLimit != null &&
              global.fpsLimit! > 0 &&
              global.fpsLimit! <= homeMaxRefreshRate,
        PerfField.refreshRate =>
          global.refreshRate != null &&
              global.refreshRate! > 0 &&
              global.refreshRate! <= homeMaxRefreshRate,
        PerfField.tdpWatts =>
          global.tdpWatts != null && global.tdpWatts! <= homeIdleTdpWatts,
        PerfField.performanceProfile =>
          global.performanceProfile == 'low-power' ||
              (global.performanceProfile == customProfile &&
                  global.tdpWatts != null &&
                  global.tdpWatts! <= homeIdleTdpWatts),
        _ => true,
      };
    }).toSet();
    if (fields.isEmpty) return const [];
    Log.perf.info(
      'restoring global profile on startup: '
      '${fields.map((f) => f.name).join(', ')}',
    );
    var remaining = fields;
    var failed = await _write(global, remaining);
    for (final wait in retryDelays) {
      if (failed.isEmpty || _mode is _GameActive) break;
      remaining = failed.toSet();
      await delay(wait);
      if (_mode is _GameActive) break;
      failed = await _write(global, remaining);
    }
    return failed;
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
    if (await _shouldCapRefreshRate(d, homeMaxRefreshRate)) {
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
    final tdpApplied = await _applyTdpCap(
      q,
      homeIdleTdpWatts,
      failed,
      tag: 'home power-save',
    );
    touched.addAll(tdpApplied.fields);

    if (touched.isNotEmpty) {
      _mode = _HomePowerSave(baseline: baseline, touched: touched);
    }
    return failed;
  }

  Future<bool> _shouldCapRefreshRate(DisplayPerfState d, int maxRate) async {
    if (d.screenRates.isNotEmpty) {
      if (!d.screenRates.contains(maxRate)) return false;
      final current = d.refreshRate;
      if (current != null && current > 0) {
        return current > maxRate;
      }
      int? active;
      try {
        active = await display.readActiveRate();
      } on Object catch (e) {
        Log.perf.warning('active refresh rate unreadable', e);
      }
      return active == null || active > maxRate;
    }
    return d.refreshRate != null && d.refreshRate! > maxRate;
  }

  Future<_TdpCapResult> _applyTdpTarget(
    QuickSettings q,
    int watts,
    List<PerfField> failed, {
    required String tag,
  }) async {
    const empty = (
      fields: <PerfField>{},
      previousProfile: null,
      previousTdp: null,
    );
    final currentProfile = q.profile;
    if (currentProfile == null || q.profiles.isEmpty) return empty;

    if (currentProfile == customProfile) {
      final range = q.tdp;
      if (range == null) return empty;
      final target = range.withCurrent(watts).current;
      if (range.current == target) return empty;
      try {
        await quick.setTdp(target);
        Log.perf.info('$tag: set tdpWatts = $target');
        return (
          fields: const {PerfField.tdpWatts},
          previousProfile: null,
          previousTdp: range.current,
        );
      } on Object catch (e) {
        Log.perf.warning('$tag: set tdpWatts = $target failed', e);
        failed.add(PerfField.tdpWatts);
        return empty;
      }
    }

    if (!q.profiles.contains(customProfile)) return empty;

    try {
      await quick.setPerformanceProfile(customProfile);
    } on Object catch (e) {
      Log.perf.warning('$tag: switch to $customProfile failed', e);
      failed.add(PerfField.performanceProfile);
      return empty;
    }

    final range = await waitForTdp(quick, delay);
    if (range == null) {
      Log.perf.warning(
        '$tag: TDP range unavailable, restoring $currentProfile',
      );
      await _rollbackProfile(currentProfile);
      failed.add(PerfField.tdpWatts);
      return empty;
    }

    final target = range.withCurrent(watts).current;
    if (range.current == target) {
      return (
        fields: const {PerfField.performanceProfile},
        previousProfile: currentProfile,
        previousTdp: range.current,
      );
    }

    try {
      await quick.setTdp(target);
      Log.perf.info(
        '$tag: set performanceProfile = $customProfile, tdpWatts = $target',
      );
      return (
        fields: const {PerfField.performanceProfile, PerfField.tdpWatts},
        previousProfile: currentProfile,
        previousTdp: range.current,
      );
    } on Object catch (e) {
      Log.perf.warning('$tag: set tdpWatts = $target failed', e);
      await _rollbackProfile(currentProfile);
      failed.add(PerfField.tdpWatts);
      return empty;
    }
  }

  Future<_TdpCapResult> _applyTdpCap(
    QuickSettings q,
    int maxWatts,
    List<PerfField> failed, {
    required String tag,
  }) async {
    const empty = (
      fields: <PerfField>{},
      previousProfile: null,
      previousTdp: null,
    );
    final currentProfile = q.profile;
    if (currentProfile == null || q.profiles.isEmpty) return empty;

    // Already in custom profile with exposed TDP range.
    if (currentProfile == customProfile) {
      final range = q.tdp;
      if (range == null) return empty;
      final target = range.withCurrent(maxWatts).current;
      if (range.current <= target) return empty;
      try {
        await quick.setTdp(target);
        Log.perf.info('$tag: set tdpWatts = $target');
        return (
          fields: const {PerfField.tdpWatts},
          previousProfile: null,
          previousTdp: range.current,
        );
      } on Object catch (e) {
        Log.perf.warning('$tag: set tdpWatts = $target failed', e);
        failed.add(PerfField.tdpWatts);
        return empty;
      }
    }

    // Respect an already low-power profile.
    if (currentProfile == 'low-power' || !q.profiles.contains(customProfile)) {
      return empty;
    }

    // Switch transiently to custom to apply the TDP ceiling.
    try {
      await quick.setPerformanceProfile(customProfile);
    } on Object catch (e) {
      Log.perf.warning('$tag: switch to $customProfile failed', e);
      failed.add(PerfField.performanceProfile);
      return empty;
    }

    final range = await waitForTdp(quick, delay);
    if (range == null) {
      Log.perf.warning(
        '$tag: TDP range unavailable, restoring $currentProfile',
      );
      await _rollbackProfile(currentProfile);
      failed.add(PerfField.tdpWatts);
      return empty;
    }

    final target = range.withCurrent(maxWatts).current;
    if (range.current <= target) {
      await _rollbackProfile(currentProfile);
      return empty;
    }

    try {
      await quick.setTdp(target);
      Log.perf.info(
        '$tag: set performanceProfile = $customProfile, tdpWatts = $target',
      );
      return (
        fields: const {PerfField.performanceProfile, PerfField.tdpWatts},
        previousProfile: currentProfile,
        previousTdp: range.current,
      );
    } on Object catch (e) {
      Log.perf.warning('$tag: set tdpWatts = $target failed', e);
      await _rollbackProfile(currentProfile);
      failed.add(PerfField.tdpWatts);
      return empty;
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
    String? eppPref;
    final eppPort = epp;
    if (eppPort != null && eppPort.isAvailable()) {
      try {
        eppPref = await eppPort.read();
      } on EppException catch (e) {
        Log.perf.warning('baseline: epp unreadable', e);
      } on Object catch (e) {
        Log.perf.warning('baseline: epp unreadable', e);
      }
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
      cpuBoost: q.cpuBoost,
      smtEnabled: q.smtEnabled,
      cpuCores: q.cpuCores?.current,
      epp: eppPref,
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
      await quick.setGpuClock((v as int).clamp(range.min, range.effectiveMax));
    });
    await set(PerfField.cpuBoost, (v) => quick.setCpuBoost(enabled: v as bool));
    await set(PerfField.smtEnabled, (v) => quick.setSmt(enabled: v as bool));
    await set(PerfField.cpuCores, (v) async {
      final range = (await quick.read()).cpuCores;
      if (range == null) throw StateError('no CPU cores range');
      await quick.setCpuCores(range.withCurrent(v as int).current);
    });
    final eppPort = epp;
    if (eppPort != null &&
        eppPort.isAvailable() &&
        fields.contains(PerfField.epp) &&
        profile.epp != null) {
      try {
        await eppPort.setPreference(profile.epp!);
        Log.perf.info('set epp = ${profile.epp}');
      } on EppException catch (e) {
        Log.perf.warning('set epp = ${profile.epp} failed', e);
        failed.add(PerfField.epp);
      } on Object catch (e) {
        Log.perf.warning('set epp = ${profile.epp} failed', e);
        failed.add(PerfField.epp);
      }
    }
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
