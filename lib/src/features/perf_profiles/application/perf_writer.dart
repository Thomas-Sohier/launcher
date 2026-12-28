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
    required this.delay,
  });

  final DisplayPerfPort display;
  final QuickSettingsPort quick;
  final PerfOverlayPort overlay;
  final EppPort? epp;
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

  /// L'état de la console, avant que le launcher n'y touche. Un champ illisible
  /// reste nul et ne sera pas restauré.
  Future<GamePerfProfile> readBaseline() async {
    final d = await readDisplay();
    final q = await readQuick();
    final level = overlay.isAvailable
        ? await _tryRead('perf overlay', overlay.read)
        : null;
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
      gpuClockMhz: q.gpuClock?.target,
      cpuBoost: q.cpuBoost,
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
      if ((wanted ?? (await readQuick()).profile) == customProfile) {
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
