// Applique le profil effectif d'un jeu et les couches transitoires
// (`perf_layers.dart`), puis restaure le global au retour à l'accueil. Au
// mieux : un réglage refusé n'empêche pas les autres et ne bloque jamais le
// cycle de vie ; les échecs sont rendus à l'appelant. Les profils enregistrés
// ne sont jamais modifiés.

import 'dart:async';

import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_layers.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_writer.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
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
    this.cpuFreq,
    this.apuPower,
    this.gpuClockRange,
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
  final CpuFreqPort? cpuFreq;
  final ApuPowerPort? apuPower;
  final GpuClockRangePort? gpuClockRange;
  final Delay delay;

  late final _writer = PerfWriter(
    display: display,
    quick: quick,
    overlay: overlay,
    epp: epp,
    cpuFreq: cpuFreq,
    apuPower: apuPower,
    gpuClockRange: gpuClockRange,
    delay: delay,
  );

  final _mutatedListeners = <void Function()>{};

  /// Registers a listener invoked after a background perf mutation finishes and
  /// releases the serial queue so open UI surfaces can re-read real hardware
  /// state. Returns a disposer to unregister it.
  void Function() addMutatedListener(void Function() listener) {
    _mutatedListeners.add(listener);
    return () => _mutatedListeners.remove(listener);
  }

  void _notifyMutated() {
    for (final listener in List.of(_mutatedListeners)) {
      listener();
    }
  }

  _Context _context = const _Neutral();

  /// L'état d'avant, lu en quittant [_Neutral].
  GamePerfProfile _baseline = GamePerfProfile.empty;
  PowerTarget? _powerSource;
  EcoCap? _eco;

  /// Champs écrits ou touchés à la main, à rétablir en revenant au neutre.
  final _dirty = <PerfField>{};
  final _held = <PerfField, _Held>{};

  /// Champs réglés à la main pendant [_overridesOf], que chaque couche laisse
  /// donc tranquilles : jusqu'à la fermeture de ce jeu, ou jusqu'à ce que la
  /// couche change (branchement, fin du mode éco).
  final _powerSourceOverrides = <PerfField>{};
  final _ecoOverrides = <PerfField>{};
  String? _overridesOf;

  /// Champs touchés à la main pendant le passage en cours, qui ne les écrit
  /// plus.
  final _interrupted = <PerfField>{};

  /// Identifiant du jeu en cours dont l'état sera rétabli, nul sinon.
  String? get appliedId => switch (_context) {
    _Game(:final appId) => appId,
    _Neutral() || _Home() => null,
  };

  /// True while transient Home power-save is active.
  bool get isHomePowerSave => _context is _Home;

  /// What the player set for the fields Home power-save lowers for now: the
  /// default profile, or the state before it. Empty outside Home. The quick
  /// menu shows and steps these values rather than the lowered ones.
  Future<GamePerfProfile> settingsUnderHome() async {
    if (_context is! _Home || _held.isEmpty) return GamePerfProfile.empty;
    final saved = (await profiles()).activeGlobal.over(_baseline);
    var result = GamePerfProfile.empty;
    if (_context is! _Home) return result;
    for (final MapEntry(key: field, value: held) in _held.entries) {
      result = result.withField(field, saved.valueOf(field) ?? held.under);
    }
    return result;
  }

  /// True while an automatic Battery Eco cap is registered.
  bool get isEcoCapActive => _eco != null;

  final _serialKey = Object();
  Future<Object?>? _tail;
  bool _mutated = false;

  /// Serializes all perf hardware reads/writes through a single queue.
  /// Re-entrant within the same zone so nested applier calls inside an outer
  /// [serialize] block do not deadlock.
  Future<T> serialize<T>(Future<T> Function() action) {
    if (identical(Zone.current[_serialKey], this)) return action();
    final previous = _tail;
    final run = previous == null
        ? Future.sync(() => runZoned(action, zoneValues: {_serialKey: this}))
        : previous.then(
            (_) => runZoned(action, zoneValues: {_serialKey: this}),
          );
    late final Future<Object?> tail;
    tail = run.then<Object?>((_) => null, onError: (_) => null).whenComplete(
      () {
        if (identical(_tail, tail)) _tail = null;
      },
    );
    _tail = tail;
    return run;
  }

  Future<List<PerfField>> _serialMutate(
    Future<List<PerfField>> Function() job,
  ) {
    if (identical(Zone.current[_serialKey], this)) return job();
    final run = serialize(() {
      _mutated = false;
      return job();
    });
    return run.then((failed) {
      if (_mutated) _notifyMutated();
      return failed;
    });
  }

  /// Applique le profil effectif de [appId] puis les couches enregistrées ;
  /// sans effet si le jeu est déjà en place. Renvoie les réglages en échec.
  Future<List<PerfField>> apply(String appId) =>
      _serialMutate(() => _apply(appId));

  /// Re-applies the active profile for [appId] in a single pass without
  /// `restore()` + `apply()` flicker. When [fields] is provided, only those
  /// fields are written (falling back to [_apply] if [appId] is not active).
  /// When [manualOverride] is true, the automatic layers leave the written
  /// fields alone; otherwise they take them back.
  Future<List<PerfField>> reapply(
    String appId, {
    Set<PerfField>? fields,
    bool manualOverride = false,
  }) => _serialMutate(
    () => _reapply(appId, fields: fields, manualOverride: manualOverride),
  );

  /// Applies a single global [field] = [value] live while outside a game
  /// (Home / Neutral), marking it touched so Home power-save does not fight it.
  Future<List<PerfField>> applyHomeField(PerfField field, Object? value) =>
      _serialMutate(() => _applyHomeField(field, value));

  /// Remet le global (ou l'état initial pour les champs qu'il ne fixe pas).
  Future<List<PerfField>> restore() =>
      _serialMutate(() async => (await _release()).failed);

  /// Applies the saved global profile on startup (CPU boost, SMT, CPU cores,
  /// EPP, GPU clock, scaling/overlay…) so kernel-reset settings survive reboot.
  /// Retries briefly on cold-boot D-Bus races (PowerStation / steamos-manager).
  Future<List<PerfField>> applyGlobalOnStartup({
    List<Duration> retryDelays = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
    ],
  }) => _serialMutate(() => _applyGlobalOnStartup(retryDelays));

  /// Applies transient runtime power-save while on Home (60 Hz + low TDP),
  /// without modifying the user's saved default profile.
  /// No-op while already in Home power-save so manual Home tweaks are never
  /// fought until the next Home return.
  ///
  /// [gameEnded] false: the game waits behind the home, and finds its manual
  /// overrides again when the player returns to it.
  Future<List<PerfField>> enterHome({bool gameEnded = false}) =>
      _serialMutate(() {
        if (gameEnded) _keepOverridesOf(null);
        return _enterHome();
      });

  void _keepOverridesOf(String? appId) {
    if (appId == _overridesOf) return;
    _overridesOf = appId;
    _powerSourceOverrides.clear();
    _ecoOverrides.clear();
  }

  /// Le menu rapide va modifier des réglages pendant [appId] : retient l'état
  /// d'avant pour que la fermeture du jeu le rétablisse. Sans effet si un jeu
  /// est déjà suivi.
  Future<void> begin(String appId) => serialize(() async {
    if (_context is _Game) return;
    await _release();
    _keepOverridesOf(appId);
    _context = _Game(appId);
    _baseline = await _writer.readBaseline();
    Log.perf.info('quick menu opened over "$appId": baseline kept for restore');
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
  }) => _serialMutate(() async {
    final cap = EcoCap(
      tdpWatts: tdpWatts,
      fpsLimit: fpsLimit,
      refreshRate: refreshRate,
    );
    if (cap == _eco) return const [];
    final replaced = _eco != null;
    if (!replaced) _ecoOverrides.clear();
    _eco = cap;
    if (_context is! _Game) return const [];
    _mutated = true;
    return [
      // Un plafond qui change repart de ce qu'il y avait dessous.
      if (replaced) ...await _reconcile(powerSource: _powerSource),
      if (_eco == cap) ...await _reconcileGame(),
    ];
  });

  /// Removes the transient eco cap; fields it lowered go back to what the
  /// layers below want now.
  Future<List<PerfField>> clearEcoCap() => _serialMutate(() async {
    if (_eco == null) return const [];
    _eco = null;
    _ecoOverrides.clear();
    if (_context is! _Game) return const [];
    _mutated = true;
    return _reconcileGame();
  });

  /// Applies a non-destructive transient AC/Battery profile on top of the
  /// active game profile (below Eco Max and manual override in priority).
  /// On battery ([pluggedIn] false) it only lowers what the game asks for.
  /// Never mutates saved [PerfProfiles].
  Future<List<PerfField>> applyPowerSourceProfile({
    required bool pluggedIn,
    required int tdpWatts,
    required int refreshRate,
  }) => _serialMutate(() async {
    final target = (
      pluggedIn: pluggedIn,
      tdpWatts: tdpWatts,
      refreshRate: refreshRate,
    );
    if (target == _powerSource) return const [];
    if (pluggedIn != _powerSource?.pluggedIn) _powerSourceOverrides.clear();
    _powerSource = target;
    if (_context is! _Game) return const [];
    _mutated = true;
    return _reconcileGame();
  });

  /// Removes the transient AC/Battery profile and restores what was below it
  /// when a game is active.
  Future<List<PerfField>> clearPowerSourceProfile() => _serialMutate(() async {
    if (_powerSource == null) return const [];
    _powerSource = null;
    _powerSourceOverrides.clear();
    if (_context is! _Game) return const [];
    _mutated = true;
    return _reconcileGame();
  });

  /// Un réglage de [field] vient d'être écrit à la main : en jeu il sera
  /// rétabli à la fermeture, et les couches automatiques qui le gèrent le
  /// laissent tranquille d'ici là, sans lâcher leurs autres champs ; sur
  /// l'accueil il empêche l'économie d'énergie de reprendre la main sur ce
  /// réglage pendant cette visite.
  void markTouched(PerfField field) {
    // Un TDP n'existe que dans le mode `custom` : les deux vont ensemble.
    const power = {PerfField.performanceProfile, PerfField.tdpWatts};
    var dropped = {field};
    switch (_context) {
      case _Neutral():
        return;
      case _Home():
        if (field == PerfField.performanceProfile) dropped = power;
        _dirty.removeAll(dropped);
        Log.perf.info('home power-save: manual override on ${field.name}');
      case _Game():
        if (power.contains(field)) dropped = power;
        _dirty.add(field);
        if (_powerSource != null && powerSourceFields.contains(field)) {
          _powerSourceOverrides.addAll(dropped);
          Log.perf.info(
            'power source profile: manual override on ${field.name}',
          );
        }
        if (_eco != null && ecoCapFields.contains(field)) {
          _ecoOverrides.addAll(dropped);
          Log.perf.info('battery eco: manual override on ${field.name}');
        }
    }
    _held.removeWhere((f, _) => dropped.contains(f));
    _interrupted.addAll(dropped);
  }

  Future<List<PerfField>> _apply(String appId) async {
    if (appliedId == appId) return const [];
    final saved = (await profiles()).effectiveFor(appId);
    // Un autre jeu ou l'économie d'énergie d'accueil en place : repartir
    // d'abord du global / de l'état d'avant, sans réécrire les champs que
    // [saved] va aussitôt écraser (évite un aller-retour 60 → 144 → 60 Hz).
    final previousBaseline = _baseline;
    final skipped = (await _release(skip: saved.fields)).skipped;
    _keepOverridesOf(appId);
    _context = _Game(appId);
    _baseline = _mergeBaseline(
      await _writer.readBaseline(),
      previousBaseline,
      skipped,
    );
    _mutated = true;
    Log.perf.info(
      'applying profile for "$appId": '
      '${saved.fields.map((f) => f.name).join(', ')}',
    );
    _dirty.addAll(saved.fields);
    return [
      ...await _writer.write(saved, saved.fields, baseline: _baseline),
      ...await _reconcileGame(),
    ];
  }

  Future<List<PerfField>> _reapply(
    String appId, {
    Set<PerfField>? fields,
    bool manualOverride = false,
  }) async {
    if (appliedId != appId) return _apply(appId);
    final saved = (await profiles()).effectiveFor(appId);
    var target = saved.over(_baseline);
    if (saved.tdpBoostCapped == true) {
      target = target
          .withField(PerfField.tdpSpptWatts, saved.tdpSpptWatts)
          .withField(PerfField.tdpFpptWatts, saved.tdpFpptWatts);
    }
    _mutated = true;
    if (fields == null) {
      final writeFields = {..._dirty, ...saved.fields};
      _dirty
        ..clear()
        ..addAll(saved.fields);
      _held.clear();
      _powerSourceOverrides.clear();
      _ecoOverrides.clear();
      Log.perf.info(
        'reapplying profile for "$appId": '
        '${writeFields.map((f) => f.name).join(', ')}',
      );
      return [
        ...await _writer.write(target, writeFields, baseline: _baseline),
        ...await _reconcileGame(),
      ];
    }
    _dirty.addAll(fields);
    final failed = <PerfField>[];
    if (fields.contains(PerfField.tdpWatts) &&
        !fields.contains(PerfField.performanceProfile) &&
        target.tdpWatts is int) {
      final q = await _writer.readQuick();
      if (q.profile != customProfile) {
        await _writer.applyTdp(q, (
          watts: target.tdpWatts!,
          onlyLower: false,
        ), failed);
        final rest = {
          ...fields.difference({PerfField.tdpWatts}),
          if (!failed.contains(PerfField.tdpWatts) &&
              target.tdpBoostCapped == true)
            PerfField.tdpBoostCapped,
        };
        if (rest.isNotEmpty) {
          failed.addAll(await _writer.write(target, rest, baseline: _baseline));
        }
      } else {
        failed.addAll(await _writer.write(target, fields, baseline: _baseline));
      }
    } else {
      failed.addAll(await _writer.write(target, fields, baseline: _baseline));
    }
    if (manualOverride) {
      for (final f in fields) {
        if (!failed.contains(f)) markTouched(f);
      }
    } else {
      _held.removeWhere((f, _) => fields.contains(f));
      _powerSourceOverrides.removeAll(fields);
      _ecoOverrides.removeAll(fields);
      failed.addAll(await _reconcileGame());
    }
    return failed;
  }

  Future<List<PerfField>> _applyHomeField(
    PerfField field,
    Object? value,
  ) async {
    _mutated = true;
    final failed = <PerfField>[];
    const pairedFields = {
      PerfField.tdpBoostCapped,
      PerfField.tdpSpptWatts,
      PerfField.tdpFpptWatts,
      PerfField.gpuClockMinMhz,
      PerfField.gpuClockMhz,
      PerfField.tdpWatts,
    };
    final base = pairedFields.contains(field)
        ? (await profiles()).activeGlobal
        : GamePerfProfile.empty;
    final target = base.withField(field, value);
    if (field == PerfField.tdpWatts && value is int) {
      final q = await _writer.readQuick();
      await _writer.applyTdp(q, (watts: value, onlyLower: false), failed);
      if (!failed.contains(PerfField.tdpWatts) &&
          target.tdpBoostCapped == true) {
        failed.addAll(
          await _writer.write(target, {
            PerfField.tdpBoostCapped,
          }, baseline: _baseline),
        );
      }
    } else {
      failed.addAll(await _writer.write(target, {field}, baseline: _baseline));
    }
    if (failed.isEmpty) markTouched(field);
    return failed;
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
    _interrupted.clear();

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
      cpuBoost: under(PerfField.cpuBoost, q.cpuBoost),
    );
    final plan = planLayers(
      input,
      powerSource: powerSource,
      cap: cap,
      powerSourceOverrides: _powerSourceOverrides,
      capOverrides: cap is EcoCap ? _ecoOverrides : const {},
    );
    final wanted = <PerfField, Object?>{
      PerfField.refreshRate: plan.refreshRate,
      PerfField.fpsLimit: plan.fpsLimit,
      PerfField.epp: plan.epp,
      PerfField.cpuBoost: plan.cpuBoost,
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
      if (value == null || _interrupted.contains(f)) return;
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
      if (_interrupted.contains(f)) return;
      _held[f] = (under: held == null ? current : held.under, written: value);
    }

    await lower(PerfField.refreshRate, d.refreshRate);
    await lower(PerfField.fpsLimit, d.fpsLimit);
    final goal = plan.tdp;
    if (goal != null && !_interrupted.contains(PerfField.tdpWatts)) {
      final change = await _writer.applyTdp(q, goal, failed);
      if (change != null) {
        void hold(PerfField f, Object? previous, Object written) {
          final before = _held[f]?.under ?? previous;
          if (before == null) return;
          _dirty.add(f);
          if (_interrupted.contains(f)) return;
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
    await lower(PerfField.cpuBoost, q.cpuBoost);
    // Le plafond CPU est un bonus : son échec ne concerne pas le joueur.
    if (cap != null) {
      failed
        ..remove(PerfField.epp)
        ..remove(PerfField.cpuBoost);
    }
    return failed;
  }

  /// Revient au neutre : chaque champ écrit reprend le global, sinon l'état
  /// d'avant. Les champs dans [skip] ne sont pas réécrits (l'appelant va les
  /// écraser ou les plafonner aussitôt), ce qui évite un aller-retour inutile
  /// (ex. 60 → 144 → 60 Hz qui provoque un flash noir DRM).
  Future<({List<PerfField> failed, Set<PerfField> skipped})> _release({
    Set<PerfField> skip = const {},
  }) async {
    final from = _context;
    if (from is _Neutral) {
      return (failed: const <PerfField>[], skipped: const <PerfField>{});
    }
    final fields = {..._dirty};
    _context = const _Neutral();
    _dirty.clear();
    _held.clear();
    if (fields.isEmpty) {
      return (failed: const <PerfField>[], skipped: const <PerfField>{});
    }
    final skipped = fields.intersection(skip);
    final toWrite = fields.difference(skipped);
    if (toWrite.isEmpty) return (failed: const <PerfField>[], skipped: skipped);
    _mutated = true;
    Log.perf.info(
      'restoring global profile '
      '(touched: ${toWrite.map((f) => f.name).join(', ')})',
    );
    var target = (await profiles()).activeGlobal.over(_baseline);
    // Under gamescope 3.17, writing 0 to GAMESCOPE_DYNAMIC_REFRESH does not
    // always raise the panel back from 60 Hz to 144 Hz. Explicitly push the
    // highest supported refresh rate when targeting unlimited or > 60 FPS with
    // a dynamic/unset baseline.
    final fps = target.fpsLimit;
    if (from is _Home &&
        toWrite.contains(PerfField.refreshRate) &&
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
    return (failed: await _writer.write(target, toWrite), skipped: skipped);
  }

  static GamePerfProfile _mergeBaseline(
    GamePerfProfile fresh,
    GamePerfProfile previous,
    Set<PerfField> keep,
  ) {
    var result = fresh;
    for (final field in keep) {
      result = result.withField(field, previous.valueOf(field));
    }
    return result;
  }

  Future<List<PerfField>> _enterHome() async {
    if (_context is _Home) return const [];
    final global = (await profiles()).activeGlobal;
    final skip = <PerfField>{
      if ((global.refreshRate ?? 0) == 0 ||
          global.refreshRate! > homeMaxRefreshRate)
        PerfField.refreshRate,
      if ((global.fpsLimit ?? 0) == 0 || global.fpsLimit! > homeMaxRefreshRate)
        PerfField.fpsLimit,
    };
    final previousBaseline = _baseline;
    final skipped = (await _release(skip: skip)).skipped;
    _baseline = _mergeBaseline(
      await _writer.readBaseline(),
      previousBaseline,
      skipped,
    );
    _dirty.addAll(skipped);
    if (skipped.isNotEmpty) {
      // L'écran porte encore les valeurs du jeu : le plafond part de celles du
      // lanceur, sinon une limite plus basse du jeu resterait à l'accueil.
      final own = global.over(_baseline);
      final d = await _writer.readDisplay();
      for (final (field, current) in [
        (PerfField.refreshRate, d.refreshRate),
        (PerfField.fpsLimit, d.fpsLimit),
      ]) {
        final under = own.valueOf(field);
        if (current == null || under == null || !skipped.contains(field)) {
          continue;
        }
        _held[field] = (under: under, written: current);
      }
    }
    final failed = await _reconcile(cap: _homeCap);
    // Rien d'abaissé : on réessaiera au prochain retour.
    if (_dirty.isNotEmpty) {
      _context = const _Home();
      _mutated = true;
    }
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
    _mutated = true;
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
