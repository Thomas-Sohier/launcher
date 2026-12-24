// Applique le profil effectif d'un jeu et les couches transitoires
// (`perf_layers.dart`), puis restaure le global au retour à l'accueil. Au
// mieux : un réglage refusé n'empêche pas les autres et ne bloque jamais le
// cycle de vie ; les échecs sont rendus à l'appelant. Les profils enregistrés
// ne sont jamais modifiés.

import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/epp_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_layers.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_writer.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

sealed class _Context {
  const _Context();
}

/// Rien à rétablir.
final class _Neutral extends _Context {
  const _Neutral();
}

final class _Home extends _Context {
  const _Home();
}

final class _Game extends _Context {
  const _Game(this.appId);

  final String appId;
}

/// Un champ tenu par une couche : la valeur à remettre et celle écrite.
typedef _Held = ({Object? under, Object written});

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

  static const _homeCap = HomeCap(
    tdpWatts: homeIdleTdpWatts,
    fpsLimit: homeMaxRefreshRate,
    refreshRate: homeMaxRefreshRate,
  );

  final Future<PerfProfiles> Function() profiles;
  final DisplayPerfPort display;
  final QuickSettingsPort quick;
  final PerfOverlayPort overlay;
  final EppPort? epp;
  final Delay delay;

  late final _writer = PerfWriter(
    display: display,
    quick: quick,
    overlay: overlay,
    epp: epp,
    delay: delay,
  );

  /// Invoked when the user manually touches a capped field while eco cap is
  /// active.
  void Function()? onEcoManualOverride;

  /// Invoked when the user manually touches a managed field while an automatic
  /// AC/Battery power-source profile is active.
  void Function()? onPowerSourceManualOverride;

  _Context _context = const _Neutral();

  /// L'état d'avant, lu en quittant [_Neutral].
  GamePerfProfile _baseline = GamePerfProfile.empty;
  PowerTarget? _powerSource;
  EcoCap? _eco;

  /// Champs écrits ou touchés à la main, à rétablir en revenant au neutre.
  final _dirty = <PerfField>{};
  final _held = <PerfField, _Held>{};
  bool _homeOverridden = false;

  /// Avance quand une couche est annulée à la main : un passage en cours
  /// s'arrête d'écrire.
  int _cancellations = 0;

  /// Identifiant du jeu en cours dont l'état sera rétabli, nul sinon.
  String? get appliedId => switch (_context) {
    _Game(:final appId) => appId,
    _Neutral() || _Home() => null,
  };

  /// True while transient Home power-save is active.
  bool get isHomePowerSave => _context is _Home;

  /// True while an automatic Battery Eco cap is registered.
  bool get isEcoCapActive => _eco != null;

  /// True while an automatic AC/Battery power-source profile is registered.
  bool get isPowerSourceProfileActive => _powerSource != null;

  /// True if the user manually tweaked a perf setting during this Home visit.
  bool get isHomeOverridden => _homeOverridden;

  Future<Object?> _tail = Future.value();

  /// Les passages se suivent : un `restore` lancé pendant un `apply` attend.
  Future<List<PerfField>> _serial(Future<List<PerfField>> Function() job) {
    final run = _tail.then((_) => job());
    _tail = run.then<Object?>((_) => null, onError: (_) => null);
    return run;
  }

  /// Applique le profil effectif de [appId] puis les couches enregistrées ;
  /// sans effet si le jeu est déjà en place. Renvoie les réglages en échec.
  Future<List<PerfField>> apply(String appId) => _serial(() => _apply(appId));

  /// Remet le global (ou l'état initial pour les champs qu'il ne fixe pas).
  Future<List<PerfField>> restore() => _serial(_release);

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
  /// d'avant pour que la fermeture du jeu le rétablisse. Sans effet si un jeu
  /// est déjà suivi.
  Future<void> begin(String appId) => _serial(() async {
    if (_context is _Game) return const [];
    await _release();
    _context = _Game(appId);
    _baseline = await _writer.readBaseline();
    Log.perf.info('quick menu opened over "$appId": baseline kept for restore');
    return const [];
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
  }) => _serial(() async {
    final cap = EcoCap(
      tdpWatts: tdpWatts,
      fpsLimit: fpsLimit,
      refreshRate: refreshRate,
    );
    if (cap == _eco) return const [];
    final replaced = _eco != null;
    _eco = cap;
    if (_context is! _Game) return const [];
    return [
      // Un plafond qui change repart de ce qu'il y avait dessous.
      if (replaced) ...await _reconcile(powerSource: _powerSource),
      if (_eco == cap) ...await _reconcileGame(),
    ];
  });

  /// Removes the transient eco cap; fields it lowered go back to what the
  /// layers below want now.
  Future<List<PerfField>> clearEcoCap() => _serial(() async {
    if (_eco == null) return const [];
    _eco = null;
    return _context is _Game ? _reconcileGame() : const [];
  });

  /// Applies a non-destructive transient AC/Battery profile on top of the
  /// active game profile (below Eco Max and manual override in priority).
  /// Never mutates saved [PerfProfiles].
  Future<List<PerfField>> applyPowerSourceProfile({
    required int tdpWatts,
    required int refreshRate,
  }) => _serial(() async {
    final target = (tdpWatts: tdpWatts, refreshRate: refreshRate);
    if (target == _powerSource) return const [];
    _powerSource = target;
    return _context is _Game ? _reconcileGame() : const [];
  });

  /// Removes the transient AC/Battery profile and restores what was below it
  /// when a game is active.
  Future<List<PerfField>> clearPowerSourceProfile() => _serial(() async {
    if (_powerSource == null) return const [];
    _powerSource = null;
    return _context is _Game ? _reconcileGame() : const [];
  });

  /// Un réglage de [field] vient d'être écrit à la main : en jeu il sera
  /// rétabli à la fermeture ; sur l'accueil il empêche l'économie d'énergie de
  /// reprendre la main sur ce réglage pendant cette visite. La couche
  /// automatique qui gère ce champ est annulée.
  void markTouched(PerfField field) {
    var dropped = {field};
    var overridesEco = false;
    switch (_context) {
      case _Neutral():
        return;
      case _Home():
        if (field == PerfField.performanceProfile) {
          dropped = {field, PerfField.tdpWatts};
        }
        _dirty.removeAll(dropped);
        _homeOverridden = true;
        Log.perf.info('home power-save: manual override on ${field.name}');
      case _Game():
        if (field == PerfField.performanceProfile ||
            field == PerfField.tdpWatts) {
          dropped = {PerfField.performanceProfile, PerfField.tdpWatts};
        }
        _dirty.add(field);
        overridesEco = _eco != null && ecoCapFields.contains(field);
    }
    _held.removeWhere((f, _) => dropped.contains(f));
    final overridesPowerSource =
        _powerSource != null && powerSourceFields.contains(field);
    if (!overridesEco && !overridesPowerSource) return;

    _cancellations++;
    if (overridesEco) _eco = null;
    if (overridesPowerSource) _powerSource = null;
    // Le reste de la couche annulée garde sa valeur jusqu'à la fermeture.
    _held.removeWhere(
      (f, _) => _powerSource == null || !powerSourceFields.contains(f),
    );
    if (overridesEco) {
      Log.perf.info('battery eco: manual override on ${field.name}');
      onEcoManualOverride?.call();
    }
    if (overridesPowerSource) {
      Log.perf.info('power source profile: manual override on ${field.name}');
      onPowerSourceManualOverride?.call();
    }
  }

  Future<List<PerfField>> _apply(String appId) async {
    if (appliedId == appId) return const [];
    final saved = (await profiles()).effectiveFor(appId);
    // Un autre jeu ou l'économie d'énergie d'accueil en place : repartir
    // d'abord du global / de l'état d'avant.
    await _release();
    _context = _Game(appId);
    _baseline = await _writer.readBaseline();
    Log.perf.info(
      'applying profile for "$appId": '
      '${saved.fields.map((f) => f.name).join(', ')}',
    );
    _dirty.addAll(saved.fields);
    return [
      ...await _writer.write(saved, saved.fields),
      ...await _reconcileGame(),
    ];
  }

  Future<List<PerfField>> _reconcileGame() =>
      _reconcile(powerSource: _powerSource, cap: _eco);

  /// Amène la machine à ce que les couches données veulent, en n'écrivant que
  /// ce qui diffère ; un champ qu'elles ne réclament plus retrouve sa valeur
  /// d'avant.
  Future<List<PerfField>> _reconcile({
    PowerTarget? powerSource,
    PerfCap? cap,
  }) async {
    if (powerSource == null && cap == null && _held.isEmpty) return const [];
    final cancellations = _cancellations;
    bool cancelled() => cancellations != _cancellations;

    final d = await _writer.readDisplay();
    final q = await _writer.readQuick();
    final needsEpp = cap is EcoCap || _held.containsKey(PerfField.epp);
    final currentEpp = needsEpp ? await _writer.readEpp() : null;
    T? under<T>(PerfField f, T? current) =>
        _held.containsKey(f) ? _held[f]!.under as T? : current;
    final rate = under(PerfField.refreshRate, d.refreshRate);
    final input = LayerInput(
      refreshRate: rate,
      fpsLimit: under(PerfField.fpsLimit, d.fpsLimit),
      screenRates: d.screenRates,
      // Une fréquence déjà abaissée par nous ne renseigne plus sur la dalle.
      activeRate:
          cap != null &&
              (rate == null || rate <= 0) &&
              d.screenRates.isNotEmpty &&
              !_held.containsKey(PerfField.refreshRate)
          ? await _writer.readActiveRate()
          : null,
      performanceProfile: under(PerfField.performanceProfile, q.profile),
      tdpWatts: under(PerfField.tdpWatts, q.tdp?.current),
      epp: under(PerfField.epp, currentEpp),
      eppOptions: needsEpp ? await _writer.readEppOptions() : const [],
    );
    if (cancelled()) return const [];
    final plan = planLayers(input, powerSource: powerSource, cap: cap);
    final wanted = <PerfField, Object?>{
      PerfField.refreshRate: plan.refreshRate,
      PerfField.fpsLimit: plan.fpsLimit,
      PerfField.epp: plan.epp,
    };

    final released = {
      for (final f in _held.keys)
        if (switch (f) {
          PerfField.tdpWatts ||
          PerfField.performanceProfile => plan.tdp == null,
          _ => wanted[f] == null,
        })
          f,
    };
    var beneath = GamePerfProfile.empty;
    for (final f in released) {
      beneath = beneath.withField(f, _held.remove(f)!.under);
    }
    final failed = await _writer.write(beneath, released);

    Future<void> lower(PerfField f, Object? current) async {
      final value = wanted[f];
      final held = _held[f];
      if (value == null || cancelled()) return;
      if (value == (held == null ? current : held.written)) return;
      final errors = await _writer.write(
        GamePerfProfile.empty.withField(f, value),
        {f},
      );
      if (errors.isNotEmpty) {
        failed.addAll(errors);
        return;
      }
      _dirty.add(f);
      _held[f] = (under: held == null ? current : held.under, written: value);
    }

    await lower(PerfField.refreshRate, d.refreshRate);
    await lower(PerfField.fpsLimit, d.fpsLimit);
    final goal = plan.tdp;
    if (goal != null && !cancelled()) {
      final change = await _writer.applyTdp(q, goal, failed);
      if (change != null) {
        void hold(PerfField f, Object? previous, Object written) {
          final before = _held[f]?.under ?? previous;
          if (before == null) return;
          _dirty.add(f);
          _held[f] = (under: before, written: written);
        }

        hold(
          PerfField.performanceProfile,
          change.previousProfile,
          customProfile,
        );
        hold(PerfField.tdpWatts, change.previousTdp, change.watts);
      }
    }
    await lower(PerfField.epp, currentEpp);
    // Le plafond CPU est un bonus : son échec ne concerne pas le joueur.
    if (cap != null) failed.remove(PerfField.epp);
    return failed;
  }

  /// Revient au neutre : chaque champ écrit reprend le global, sinon l'état
  /// d'avant.
  Future<List<PerfField>> _release() async {
    final from = _context;
    if (from is _Neutral) return const [];
    final fields = {..._dirty};
    _context = const _Neutral();
    _dirty.clear();
    _held.clear();
    _homeOverridden = false;
    if (fields.isEmpty) return const [];
    Log.perf.info(
      'restoring global profile '
      '(touched: ${fields.map((f) => f.name).join(', ')})',
    );
    var target = (await profiles()).activeGlobal.over(_baseline);
    // Under gamescope 3.17, writing 0 to GAMESCOPE_DYNAMIC_REFRESH does not
    // always raise the panel back from 60 Hz to 144 Hz. Explicitly push the
    // highest supported refresh rate when targeting unlimited or > 60 FPS with
    // a dynamic/unset baseline.
    final fps = target.fpsLimit;
    if (from is _Home &&
        fields.contains(PerfField.refreshRate) &&
        (target.refreshRate ?? 0) == 0 &&
        (fps == null || fps == 0 || fps > homeMaxRefreshRate)) {
      final rates = (await _writer.readDisplay()).screenRates;
      if (rates.isNotEmpty) {
        target = target.withField(
          PerfField.refreshRate,
          rates.reduce((a, b) => a > b ? a : b),
        );
      }
    }
    return _writer.write(target, fields);
  }

  Future<List<PerfField>> _enterHome() async {
    if (_context is _Home) return const [];
    await _release();
    _baseline = await _writer.readBaseline();
    final failed = await _reconcile(cap: _homeCap);
    // Rien d'abaissé : on réessaiera au prochain retour.
    if (_dirty.isNotEmpty) _context = const _Home();
    return failed;
  }

  Future<List<PerfField>> _applyGlobalOnStartup(
    List<Duration> retryDelays,
  ) async {
    if (_context is _Game) return const [];
    final global = (await profiles()).activeGlobal;
    if (global.isEmpty) return const [];
    // Skip fields that transient home power-save is about to cap immediately
    // after, unless the global profile is already more economical than the
    // home idle cap.
    final fps = global.fpsLimit;
    final rate = global.refreshRate;
    final tdp = global.tdpWatts;
    final economicalTdp = tdp != null && tdp <= homeIdleTdpWatts;
    var remaining = global.fields.where((f) {
      return switch (f) {
        PerfField.fpsLimit =>
          fps != null && fps > 0 && fps <= homeMaxRefreshRate,
        PerfField.refreshRate =>
          rate != null && rate > 0 && rate <= homeMaxRefreshRate,
        PerfField.tdpWatts => economicalTdp,
        PerfField.performanceProfile =>
          global.performanceProfile == 'low-power' ||
              (global.performanceProfile == customProfile && economicalTdp),
        _ => true,
      };
    }).toSet();
    if (remaining.isEmpty) return const [];
    Log.perf.info(
      'restoring global profile on startup: '
      '${remaining.map((f) => f.name).join(', ')}',
    );
    var failed = await _writer.write(global, remaining);
    for (final wait in retryDelays) {
      if (failed.isEmpty || _context is _Game) break;
      remaining = failed.toSet();
      await delay(wait);
      if (_context is _Game) break;
      failed = await _writer.write(global, remaining);
    }
    return failed;
  }
}
