// Le seul chemin d'écriture d'un réglage de performance ou d'une option
// d'amélioration, pour le menu rapide comme pour la configuration de jeu :
// enregistrement dans le profil visé, mise en place sur la machine, et retour
// arrière quand elle refuse.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_session.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_profile_applier.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Values of one write, by field; a null one means « inherit ».
typedef PerfValues = Map<PerfField, Object?>;

/// The refresh rate that goes with a frame limit: the lowest one showing each
/// frame a whole number of times, else the lowest one fast enough: 40 fps on a
/// 60/144 Hz panel stays at 60 Hz. The fastest without limit (0). Null when the
/// rates of the screen are unknown. It depends on nothing else, so that the same
/// choice gives the same result on every screen.
int? pairedRefreshRate(int fpsLimit, List<int> screenRates) {
  if (screenRates.isEmpty) return null;
  final sorted = [...screenRates]..sort();
  if (fpsLimit == 0) return sorted.last;
  final enough = sorted.where((hz) => hz >= fpsLimit);
  return enough.where((hz) => hz % fpsLimit == 0).firstOrNull ??
      enough.firstOrNull ??
      sorted.last;
}

/// The refresh rate worth showing next to a frame limit: the one in force when
/// it is not the lowest of the screen, since it draws more. Null otherwise.
int? costlyRefreshRate(int? hz, List<int> screenRates) =>
    hz != null && screenRates.any((rate) => rate < hz) ? hz : null;

/// What choosing [value] for [field] writes, [saved] being what the edited
/// profile says so far: a frame limit brings its refresh rate with it.
///
/// Back to « inherit » (null), no rate is made up. The one the former limit had
/// brought goes with it; a rate the player chose otherwise stays.
PerfValues pacedValues(
  PerfField field,
  Object? value, {
  required List<int> screenRates,
  GamePerfProfile saved = GamePerfProfile.empty,
}) {
  if (field != PerfField.fpsLimit) return {field: value};
  if (value is int) {
    return {
      field: value,
      PerfField.refreshRate: ?pairedRefreshRate(value, screenRates),
    };
  }
  final former = saved.fpsLimit;
  final brought =
      former != null &&
      saved.refreshRate != null &&
      saved.refreshRate == pairedRefreshRate(former, screenRates);
  return {field: null, if (brought) PerfField.refreshRate: null};
}

final perfSettingsProvider = Provider(PerfSettings.new);

class PerfSettings {
  PerfSettings(this._ref);

  final Ref _ref;

  /// The profile of [gameId], or the global one when null. Everything is taken
  /// now, before any `await`: a write goes through even if its caller is gone.
  PerfTarget target(String? gameId) => PerfTarget._(
    _ref,
    gameId,
    _ref.read(perfProfilesProvider.notifier),
    _ref.read(perfProfilesProvider.future),
    _ref.read(perfProfileApplierProvider),
    _ref.read(enhancementSessionProvider),
  );
}

/// The writes of one profile.
class PerfTarget {
  PerfTarget._(
    this._ref,
    this.gameId,
    this._notifier,
    this.profiles,
    this._applier,
    this._session,
  );

  final Ref _ref;
  final String? gameId;
  final PerfProfilesNotifier _notifier;

  /// The profiles as they were when the target was taken.
  final Future<PerfProfiles> profiles;
  final PerfProfileApplier _applier;
  final EnhancementSession _session;

  String get _name => gameId == null ? 'global' : 'of "$gameId"';

  /// The edited profile as saved; null for a game without one.
  Future<GamePerfProfile?> saved() async {
    final loaded = await profiles;
    return gameId == null ? loaded.global : loaded.apps[gameId];
  }

  /// Saves [values]. A null one clears the field; with [claim], it also gives
  /// the game a profile of its own.
  Future<void> store(PerfValues values, {bool claim = false}) async {
    final id = gameId;
    for (final MapEntry(key: field, :value) in values.entries) {
      Log.perf.info('profile $_name: ${field.name} = $value');
      if (id == null) {
        await _notifier.setGlobalField(field, value);
      } else if (value == null && !claim) {
        await _notifier.clearGameField(id, field);
      } else {
        await _notifier.setGameField(id, field, value);
      }
    }
  }

  /// Puts [values] and [options] back as they were in [before]; a profile that
  /// only existed for them goes away.
  Future<void> restore(
    PerfValues values, {
    required GamePerfProfile? before,
    Iterable<String> options = const [],
  }) async {
    await store(values);
    final id = gameId;
    for (final key in options) {
      final former = before?.enhancements[key];
      if (id == null) {
        if (former != null) {
          await _notifier.setGlobalEnhancement(key, former);
        } else if (_ref.mounted) {
          final now = (await _ref.read(perfProfilesProvider.future)).global;
          await _notifier.setGlobal(now.withoutEnhancement(key));
        }
      } else if (former != null) {
        await _notifier.setGameEnhancement(id, key, former);
      } else {
        await _notifier.clearGameEnhancement(id, key);
      }
    }
    if (id == null || !_ref.mounted) return;
    final own = (await _ref.read(perfProfilesProvider.future)).apps[id];
    if (own == null) return;
    if (before == null) {
      if (own.isEmpty && own.enhancements.isEmpty && !own.hasLaunchOverrides) {
        await _notifier.resetApp(id);
      }
    } else if (!before.enabled) {
      await _notifier.setApp(id, own.withEnabled(enabled: false));
    }
  }

  /// The machine already took [values]: saves them.
  Future<void> record(PerfValues values) async {
    await store(values, claim: true);
    values.keys.forEach(_applier.markTouched);
  }

  /// Saves [values] and lets [apply] put them on the machine. A refusal (the
  /// fields it returns, or what it throws) undoes the saving.
  Future<List<PerfField>> write(
    PerfValues values,
    Future<List<PerfField>> Function() apply,
  ) async {
    final before = await saved();
    final former = {
      for (final field in values.keys) field: before?.valueOf(field),
    };
    await store(values, claim: true);
    final List<PerfField> failed;
    try {
      failed = await apply();
    } on Object {
      await restore(former, before: before);
      rethrow;
    }
    if (failed.isEmpty) {
      values.keys.forEach(_applier.markTouched);
    } else {
      await restore(former, before: before);
    }
    return failed;
  }

  /// Saves [value] for [option] (null gives it back to the global profile) and
  /// passes it to the running game. Throws [EnhancementException], the former
  /// choice put back.
  Future<void> setEnhancement(EnhancementOption option, String? value) async {
    final before = await saved();
    final id = gameId;
    Log.perf.info(
      'enhancement ${enhancementOf(option).id} $_name: ${option.key} = $value',
    );
    if (id == null) {
      await _notifier.setGlobalEnhancement(option.key, value ?? option.initial);
    } else if (value == null) {
      await _notifier.clearGameEnhancement(id, option.key);
    } else {
      await _notifier.setGameEnhancement(id, option.key, value);
    }
    if (!_ref.mounted) return;
    try {
      await refresh();
    } on EnhancementException {
      await restore(const {}, before: before, options: [option.key]);
      rethrow;
    }
  }

  /// Hands the choices in force to the running game, when this profile concerns
  /// it. Throws [EnhancementException].
  Future<void> refresh() async {
    final id = gameId;
    if (id != null && !_session.isCurrent(id)) return;
    await _session.refresh();
  }
}
