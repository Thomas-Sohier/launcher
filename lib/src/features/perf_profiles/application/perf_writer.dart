// Lit et écrit les réglages par les ports, pour `PerfProfileApplier`. Au mieux :
// un réglage refusé est journalisé et n'empêche pas les autres.

import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_layers.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Ce qu'un changement de TDP a touché : [previousProfile] non nul quand il a
/// fallu passer en `custom`, [previousTdp] non nul quand le TDP a été écrit.
typedef TdpChange = ({String? previousProfile, int? previousTdp, int watts});

/// Switches [quick] to [customProfile], waits for the TDP control to appear,
/// and rolls back to [previousProfile] if it never appears.
Future<TdpRange?> enableCustomTdp(
  QuickSettingsPort quick,
  Delay delay, {
  required String? previousProfile,
}) async {
  await quick.setPerformanceProfile(customProfile);
  final range = await waitForTdp(quick, delay);
  if (range == null &&
      previousProfile != null &&
      previousProfile != customProfile) {
    try {
      await quick.setPerformanceProfile(previousProfile);
    } on Object catch (e) {
      Log.perf.warning('rollback to $previousProfile failed', e);
    }
  }
  return range;
}

class PerfWriter {
  const PerfWriter({
    required this.display,
    required this.quick,
    required this.overlay,
    required this.epp,
    this.cpuFreq,
    this.apuPower,
    this.gpuClockRange,
    required this.delay,
  });

  final DisplayPerfPort display;
  final QuickSettingsPort quick;
  final PerfOverlayPort overlay;
  final EppPort? epp;
  final CpuFreqPort? cpuFreq;
  final ApuPowerPort? apuPower;
  final GpuClockRangePort? gpuClockRange;
  final Delay delay;

  Future<T?> _tryRead<T>(String what, Future<T?> Function() read) async {
    try {
      return await read();
    } on Object catch (e) {
      Log.perf.warning('$what unreadable', e);
      return null;
    }
  }

  Future<DisplayPerfState> readDisplay() async =>
      await _tryRead('display', display.read) ?? DisplayPerfState.unavailable;

  Future<QuickSettings> readQuick() async =>
      await _tryRead('quick settings', quick.read) ?? QuickSettings.unavailable;

  Future<int?> readActiveRate() =>
      _tryRead('active refresh rate', display.readActiveRate);

  Future<String?> readEpp() async {
    final port = epp;
    if (port == null || !await port.isAvailable()) return null;
    return _tryRead('epp', port.read);
  }

  Future<List<String>> readEppOptions() async {
    final port = epp;
    if (port == null || !await port.isAvailable()) return const [];
    return await _tryRead('epp preferences', port.availablePreferences) ??
        const [];
  }

  Future<CpuFreqRange?> readCpuFreq() async {
    final port = cpuFreq;
    if (port == null ||
        !(await _tryRead('cpu freq available', port.isAvailable) ?? false)) {
      return null;
    }
    return _tryRead('cpu freq', port.read);
  }

  Future<ApuPowerLimits?> readApuPower() async {
    final port = apuPower;
    if (port == null) return null;
    final caps = await _tryRead('apu power capabilities', port.capabilities);
    if (caps == null || !caps.isSupported) return null;
    return _tryRead('apu power', port.read);
  }

  Future<GpuClockBounds?> readGpuClockRange() async {
    final port = gpuClockRange;
    if (port == null ||
        !(await _tryRead('gpu clock range available', port.isAvailable) ??
            false)) {
      return null;
    }
    return _tryRead('gpu clock range', port.read);
  }

  /// L'état de la console, avant que le launcher n'y touche. Un champ illisible
  /// reste nul et ne sera pas restauré.
  Future<GamePerfProfile> readBaseline() async {
    final d = await readDisplay();
    final q = await readQuick();
    final level = overlay.isAvailable
        ? await _tryRead('perf overlay', overlay.read)
        : null;
    final cpuFreqRange = await readCpuFreq();
    final apuLimits = await readApuPower();
    final gpuBounds = await readGpuClockRange();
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
      tdpSpptWatts: apuLimits?.spptWatts,
      tdpFpptWatts: apuLimits?.fpptWatts,
      thermalLimitC: apuLimits?.thermalLimitC,
      gpuClockMhz: q.gpuClock?.target,
      gpuClockMinMhz: gpuBounds != null && gpuBounds.manual
          ? gpuBounds.currentMinMhz
          : null,
      cpuBoost: q.cpuBoost,
      cpuMaxFreqMhz: cpuFreqRange == null
          ? null
          : (cpuFreqRange.isCapped ? cpuFreqRange.currentMaxMhz : 0),
      smtEnabled: q.smtEnabled,
      cpuCores: q.cpuCores?.current,
      epp: await readEpp(),
      perfOverlayLevel: level,
    );
  }

  /// Écrit les champs de [fields] présents dans [profile], le profil de
  /// puissance avant le TDP (qui n'existe qu'en `custom`). Le TDP et la
  /// fréquence GPU viennent d'un fichier : ils sont ramenés dans la plage de la
  /// machine, et ne sont pas écrits quand elle est inconnue.
  Future<List<PerfField>> write(
    GamePerfProfile profile,
    Set<PerfField> fields, {
    GamePerfProfile? baseline,
  }) async {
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
      if ((wanted ?? (await readQuick()).profile) == customProfile) {
        await set(PerfField.tdpWatts, (v) async {
          final range = await waitForTdp(quick, delay);
          if (range == null) throw StateError('no TDP range');
          await quick.setTdp(range.withCurrent(v as int).current);
        });
      }
    }
    final apuPort = apuPower;
    const apuFieldSet = {
      PerfField.tdpBoostCapped,
      PerfField.tdpSpptWatts,
      PerfField.tdpFpptWatts,
      PerfField.thermalLimitC,
    };
    final requestedApuFields = fields.intersection(apuFieldSet);
    final tdpUpdatedWithCap =
        fields.contains(PerfField.tdpWatts) &&
        profile.tdpBoostCapped == true &&
        profile.tdpWatts != null;
    if (apuPort != null &&
        (requestedApuFields.isNotEmpty || tdpUpdatedWithCap)) {
      final caps = await _tryRead(
        'apu power capabilities',
        apuPort.capabilities,
      );
      if (caps != null && caps.isSupported) {
        final writePowerTiers =
            fields.contains(PerfField.tdpSpptWatts) ||
            fields.contains(PerfField.tdpFpptWatts) ||
            fields.contains(PerfField.tdpBoostCapped) ||
            tdpUpdatedWithCap;
        final boostCapped = profile.tdpBoostCapped == true;
        var spl = profile.tdpWatts;
        if (spl == null && boostCapped) {
          spl =
              (await readQuick()).tdp?.current ??
              (await readApuPower())?.splWatts;
        }
        int? sppt;
        int? fppt;
        if (writePowerTiers) {
          final restoreBoostOff =
              profile.tdpBoostCapped == false &&
              fields.contains(PerfField.tdpBoostCapped) &&
              profile.tdpSpptWatts == null &&
              profile.tdpFpptWatts == null;
          if (profile.tdpSpptWatts != null) {
            sppt = profile.tdpSpptWatts;
          } else if (boostCapped && spl != null) {
            sppt = spl + 2;
          } else if (restoreBoostOff && baseline?.tdpSpptWatts != null) {
            sppt = baseline!.tdpSpptWatts;
          }
          if (profile.tdpFpptWatts != null) {
            fppt = profile.tdpFpptWatts;
          } else if (boostCapped && spl != null) {
            fppt = spl + 5;
          } else if (restoreBoostOff && baseline?.tdpFpptWatts != null) {
            fppt = baseline!.tdpFpptWatts;
          }
          if (sppt != null && spl != null && sppt < spl) {
            sppt = spl;
          }
          if (fppt != null) {
            final floor = sppt ?? spl;
            if (floor != null && fppt < floor) fppt = floor;
          }
        }
        final effectiveSppt = caps.supportsSppt ? sppt : null;
        final effectiveFppt = caps.supportsFppt ? fppt : null;
        final effectiveThermal =
            caps.supportsThermalLimit &&
                fields.contains(PerfField.thermalLimitC)
            ? profile.thermalLimitC
            : null;
        if (effectiveSppt != null ||
            effectiveFppt != null ||
            effectiveThermal != null) {
          try {
            await apuPort.apply(
              spptWatts: effectiveSppt,
              fpptWatts: effectiveFppt,
              thermalLimitC: effectiveThermal,
            );
            Log.perf.info(
              'set apuPower: sppt=$effectiveSppt fppt=$effectiveFppt '
              'thermal=$effectiveThermal',
            );
          } on Object catch (e) {
            Log.perf.warning('set apuPower failed', e);
            if (effectiveSppt != null &&
                fields.contains(PerfField.tdpSpptWatts)) {
              failed.add(PerfField.tdpSpptWatts);
            }
            if (effectiveFppt != null &&
                fields.contains(PerfField.tdpFpptWatts)) {
              failed.add(PerfField.tdpFpptWatts);
            }
            if (boostCapped && fields.contains(PerfField.tdpBoostCapped)) {
              failed.add(PerfField.tdpBoostCapped);
            }
            if (effectiveThermal != null &&
                fields.contains(PerfField.thermalLimitC)) {
              failed.add(PerfField.thermalLimitC);
            }
          }
        }
      }
    }
    final gpuRangePort = gpuClockRange;
    final minMhz = profile.gpuClockMinMhz;
    final maxMhz = profile.gpuClockMhz;
    final hasMinClock = minMhz != null && minMhz > 0;
    final wantsMinField = fields.contains(PerfField.gpuClockMinMhz);
    final wantsMaxField = fields.contains(PerfField.gpuClockMhz);
    final useGpuRange =
        gpuRangePort != null &&
        (wantsMinField || wantsMaxField) &&
        (hasMinClock || wantsMinField) &&
        (await _tryRead(
              'gpu clock range available',
              gpuRangePort.isAvailable,
            ) ??
            false);
    if (useGpuRange) {
      var targetMin = hasMinClock ? minMhz : null;
      final targetMax = maxMhz != null && maxMhz > 0 ? maxMhz : null;
      if (targetMin != null && targetMax != null && targetMin > targetMax) {
        targetMin = targetMax;
      }
      try {
        await gpuRangePort.setRange(minMhz: targetMin, maxMhz: targetMax);
        Log.perf.info(
          'set gpuClockRange: min=${targetMin ?? 'auto'} '
          'max=${targetMax ?? 'auto'}',
        );
        if (targetMin == null && targetMax == null) {
          try {
            await quick.setGpuClock(null);
          } on Object catch (e) {
            Log.perf.warning('sync quick.setGpuClock(null) failed', e);
          }
        }
      } on Object catch (e) {
        Log.perf.warning('set gpuClockRange failed', e);
        if (wantsMinField) failed.add(PerfField.gpuClockMinMhz);
        if (wantsMaxField) failed.add(PerfField.gpuClockMhz);
      }
    } else {
      if (wantsMaxField && maxMhz == null) {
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
        await quick.setGpuClock(
          (v as int).clamp(range.min, range.effectiveMax),
        );
      });
    }
    await set(PerfField.cpuBoost, (v) => quick.setCpuBoost(enabled: v as bool));
    final cpuFreqPort = cpuFreq;
    if (fields.contains(PerfField.cpuMaxFreqMhz) &&
        cpuFreqPort != null &&
        (await _tryRead('cpu freq available', cpuFreqPort.isAvailable) ??
            false)) {
      final raw = profile.cpuMaxFreqMhz;
      final effective = raw != null && raw > 0 ? raw : null;
      try {
        await cpuFreqPort.setMaxFreqMhz(effective);
        Log.perf.info('set cpuMaxFreqMhz = ${effective ?? 'auto'}');
      } on Object catch (e) {
        Log.perf.warning(
          'set cpuMaxFreqMhz = ${effective ?? 'auto'} failed',
          e,
        );
        failed.add(PerfField.cpuMaxFreqMhz);
      }
    }
    await set(PerfField.smtEnabled, (v) => quick.setSmt(enabled: v as bool));
    await set(PerfField.cpuCores, (v) async {
      final range = (await quick.read()).cpuCores;
      if (range == null) throw StateError('no CPU cores range');
      await quick.setCpuCores(range.withCurrent(v as int).current);
    });
    final eppPort = epp;
    if (eppPort != null && await eppPort.isAvailable()) {
      await set(PerfField.epp, (v) => eppPort.setPreference(v as String));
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

  /// Amène le TDP à [goal], en passant en `custom` si besoin, depuis l'état
  /// lu [q]. Nul quand rien n'a changé ; le profil est remis s'il a été changé
  /// pour rien. `low-power` n'est pas quitté pour un simple plafond.
  Future<TdpChange?> applyTdp(
    QuickSettings q,
    TdpGoal goal,
    List<PerfField> failed,
  ) async {
    final current = q.profile;
    if (current == null || q.profiles.isEmpty) return null;
    final switching = current != customProfile;
    var range = q.tdp;

    Future<void> rollback() async {
      if (!switching) return;
      try {
        await quick.setPerformanceProfile(current);
      } on Object catch (e) {
        Log.perf.warning('rollback to $current failed', e);
      }
    }

    if (switching) {
      if (goal.onlyLower && current == 'low-power') return null;
      if (!q.profiles.contains(customProfile)) return null;
      try {
        range = await enableCustomTdp(quick, delay, previousProfile: current);
        Log.perf.info('set performanceProfile = $customProfile');
      } on Object catch (e) {
        Log.perf.warning('switch to $customProfile failed', e);
        failed.add(PerfField.performanceProfile);
        return null;
      }
      if (range == null) {
        Log.perf.warning('TDP range unavailable, restoring $current');
        failed.add(PerfField.tdpWatts);
        return null;
      }
    }
    if (range == null) return null;

    final previousProfile = switching ? current : null;
    final target = range.withCurrent(goal.watts).current;
    if (goal.onlyLower && range.current <= target) {
      await rollback();
      return null;
    }
    if (range.current == target) {
      return switching
          ? (previousProfile: previousProfile, previousTdp: null, watts: target)
          : null;
    }
    try {
      await quick.setTdp(target);
      Log.perf.info('set tdpWatts = $target');
    } on Object catch (e) {
      Log.perf.warning('set tdpWatts = $target failed', e);
      await rollback();
      failed.add(PerfField.tdpWatts);
      return null;
    }
    return (
      previousProfile: previousProfile,
      previousTdp: range.current,
      watts: target,
    );
  }
}
