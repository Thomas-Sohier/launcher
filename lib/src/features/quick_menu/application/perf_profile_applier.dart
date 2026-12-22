// Applique le profil effectif d'un jeu via les ports (affichage, réglages
// rapides, overlay) et restaure le global au retour à l'accueil. Au mieux :
// un réglage refusé n'empêche pas les autres et ne bloque jamais le cycle de
// vie ; les échecs sont rendus à l'appelant.

import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class PerfProfileApplier {
  PerfProfileApplier({
    required this.profiles,
    required this.display,
    required this.quick,
    required this.overlay,
    this.delay = Future<void>.delayed,
  });

  final Future<PerfProfiles> Function() profiles;
  final DisplayPerfPort display;
  final QuickSettingsPort quick;
  final PerfOverlayPort overlay;
  final Delay delay;

  String? _appliedId;
  GamePerfProfile? _baseline;
  Set<PerfField> _touched = const {};

  /// Identifiant du jeu dont le profil est en place, nul sinon.
  String? get appliedId => _appliedId;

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

  /// Le menu rapide va modifier des réglages pendant [appId] : retient l'état
  /// d'avant pour que la fermeture du jeu le rétablisse. Sans effet si le
  /// profil du jeu est déjà en place.
  Future<void> begin(String appId) => _serial(() async {
    if (_appliedId == null) {
      _appliedId = appId;
      _baseline = await _readBaseline();
      _touched = const {};
      Log.perf.info(
        'quick menu opened over "$appId": baseline kept for restore',
      );
    }
    return const <PerfField>[];
  });

  /// Un réglage de [field] vient d'être écrit à la main : il sera rétabli à la
  /// fermeture du jeu.
  void markTouched(PerfField field) => _touched = {..._touched, field};

  Future<List<PerfField>> _apply(String appId) async {
    if (_appliedId == appId) return const [];
    final all = await profiles();
    // Un autre jeu déjà en place : repartir du global avant de superposer.
    if (_appliedId != null) await _restore();
    final effective = all.effectiveFor(appId);
    if (effective.isEmpty) {
      Log.perf.fine('no perf profile for "$appId"');
      return const [];
    }
    Log.perf.info(
      'applying profile for "$appId": ${effective.fields.map((f) => f.name).join(', ')}',
    );
    _appliedId = appId;
    _baseline = await _readBaseline();
    _touched = effective.fields;
    return _write(effective, _touched);
  }

  Future<List<PerfField>> _restore() async {
    final baseline = _baseline;
    final touched = _touched;
    if (_appliedId == null) return const [];
    Log.perf.info(
      'restoring global profile after "$_appliedId" '
      '(touched: ${touched.map((f) => f.name).join(', ')})',
    );
    _appliedId = null;
    _baseline = null;
    _touched = const {};
    if (baseline == null) return const [];
    final target = (await profiles()).activeGlobal.over(baseline);
    return _write(target, touched);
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
