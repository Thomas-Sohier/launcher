// Onglet Performance du menu rapide : lit l'affichage et l'overlay à
// l'ouverture, applique chaque réglage tout de suite et l'enregistre dans le
// profil du jeu au premier plan, ou dans le global depuis l'accueil.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_applier.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

final perfMenuProvider = NotifierProvider<PerfMenuNotifier, PerfMenuState>(
  PerfMenuNotifier.new,
);

/// Choix en vigueur pour ce que règle le menu : ceux du jeu au premier plan
/// par-dessus ceux du profil global.
final quickEnhancementsProvider = Provider<EnhancementValues>((ref) {
  final ValueMap<String, String> globalEnhancements = ref.watch(
    perfProfilesProvider.select(
      (p) => ValueMap(p.value?.activeGlobal.enhancements ?? const {}),
    ),
  );
  final defaults = EnhancementValues(globalEnhancements);
  final appId = ref.watch(perfMenuProvider.select((p) => p.appId));
  if (appId == null) return defaults;
  return defaults.under(
    ref.watch(
      perfProfilesProvider.select(
        (p) => ValueMap(p.value?.effectiveFor(appId).enhancements ?? const {}),
      ),
    ),
  );
});

/// Options ajoutées au menu, sans celles que la machine ou une option coupée
/// rendent inutiles.
final quickPinsProvider = Provider<ValueList<QuickPin>>((ref) {
  final missing = ref.watch(missingEnhancementsProvider);
  final values = ref.watch(quickEnhancementsProvider);
  return ValueList([
    for (final key in ref.watch(
      settingsProvider.select((s) => ValueList(s.quickPins)),
    ))
      if (enhancementOption(key) case final option?
          when values.applies(option) &&
              !missing.containsKey(enhancementOf(option).id) &&
              !option.isMissing(missing))
        QuickPin(option),
  ]);
});

/// Pourquoi une option ajoutée au menu est sans effet sur le jeu au premier
/// plan (clé d'`AppStrings`) ; nul si elle agit, ou agira à son prochain
/// démarrage. La réponse se lit sur le disque, à chaque ouverture du menu :
/// `unwrapPrevious` écarte celle d'un autre jeu pendant une relecture.
final quickPinObstacleProvider = FutureProvider.autoDispose
    .family<String?, EnhancementOption>((ref, option) async {
      final appId = ref.watch(perfMenuProvider.select((p) => p.appId));
      if (appId == null) return null;
      final values = ref.watch(quickEnhancementsProvider);
      return ref
          .read(enhancementSessionProvider)
          .obstacle(option, appId, values);
    });

/// Ce qu'il faut pour écrire dans le profil visé.
typedef _ProfileTarget = ({
  String? appId,
  PerfProfilesNotifier profiles,
  Future<PerfProfiles> loaded,
  PerfProfileApplier applier,
});

class PerfMenuNotifier extends Notifier<PerfMenuState> {
  /// Limites d'images proposées ; 0 = pas de limite.
  static const fpsPresets = [0, 30, 40, 45, 48, 60, 72, 90, 120, 144];

  /// Celles que l'écran tient exactement : chaque image y reste un nombre
  /// entier de rafraîchissements. Toutes quand ses fréquences sont inconnues.
  static List<int> fpsPresetsFor(List<int> screenRates) => screenRates.isEmpty
      ? fpsPresets
      : [
          for (final fps in fpsPresets)
            if (fps == 0 || screenRates.any((hz) => hz % fps == 0)) fps,
        ];

  /// Computes the target display refresh rate to pair with [fpsLimit] given
  /// the panel's supported [screenRates] and [currentRefresh]. Returns null
  /// when no refresh rate change is needed or [screenRates] is empty.
  static int? targetRefreshRateForFps(
    int fpsLimit,
    List<int> screenRates,
    int? currentRefresh,
  ) {
    if (screenRates.isEmpty) return null;
    final sorted = [...screenRates]..sort();
    final maxHz = sorted.last;
    if (fpsLimit == 0) {
      if (currentRefresh == null || currentRefresh < maxHz) return maxHz;
      return null;
    }
    for (final hz in sorted) {
      if (hz >= fpsLimit && hz % fpsLimit == 0) {
        return hz;
      }
    }
    if (currentRefresh == null || fpsLimit > currentRefresh) {
      return maxHz;
    }
    return null;
  }

  @override
  PerfMenuState build() => PerfMenuState.unavailable;

  /// Routes all perf hardware writes through [PerfProfileApplier]'s single
  /// serialized queue so menu actions and background layers never interleave.
  Future<void> serialize(Future<void> Function() job) =>
      ref.read(perfProfileApplierProvider).serialize(job);

  /// Re-reads display and overlay values from hardware.
  Future<void> refreshLive() => _readLive();

  DisplayPerfPort get _display => ref.read(displayPerfPortProvider);
  PerfOverlayPort get _overlay => ref.read(perfOverlayPortProvider);

  /// Ouverture du menu : [appId] et [appTitle] du jeu au premier plan, nuls
  /// depuis l'accueil.
  Future<void> load({String? appId, String? appTitle}) async {
    final profiles = await ref.read(perfProfilesProvider.future);
    if (!ref.mounted) return;
    final override = appId == null ? null : profiles.apps[appId];
    final hasOverride = override != null && override.enabled;
    state = PerfMenuState(
      display: state.display,
      overlay: state.overlay,
      overlayAvailable: _overlay.isAvailable,
      appId: appId,
      appTitle: appTitle,
      hasOverride: hasOverride,
    );
    await _readLive();
  }

  Future<void> _readLive() async {
    DisplayPerfState display = DisplayPerfState.unavailable;
    PerfOverlayLevel? overlay;
    final port = _display;
    final hud = _overlay;
    try {
      display = await port.read();
    } on Object catch (e) {
      // Illisible : les lignes sont grisées.
      Log.perf.warning('display settings unreadable', e);
    }
    try {
      overlay = hud.isAvailable ? await hud.read() : null;
    } on Object catch (e) {
      Log.perf.warning('perf overlay unreadable', e);
    }
    if (!ref.mounted) return;
    state = PerfMenuState(
      display: display,
      overlay: overlay,
      overlayAvailable: hud.isAvailable,
      appId: state.appId,
      appTitle: state.appTitle,
      hasOverride: state.hasOverride,
    );
  }

  /// « Réinitialiser sur le global » : efface le profil du jeu et rétablit le
  /// global.
  Future<void> resetGame() => serialize(_resetGame);

  Future<void> _resetGame() async {
    final id = state.appId;
    if (id == null || !state.hasOverride) return;
    final applier = ref.read(perfProfileApplierProvider);
    final session = ref.read(enhancementSessionProvider);
    await ref.read(perfProfilesProvider.notifier).resetApp(id);
    // Le profil est effacé ; sans launcher, plus rien à remettre en place.
    if (!ref.mounted) return;
    await applier.reapply(id);
    if (!ref.mounted) return;
    state = state.copyWith(hasOverride: false);
    await _readLive();
    if (ref.mounted) await session.refresh();
  }

  /// À appeler avant d'écrire un réglage : le jeu en cours retient l'état
  /// d'avant pour le rétablir à sa fermeture.
  Future<void> prepare() async {
    final id = state.appId;
    if (id != null) await ref.read(perfProfileApplierProvider).begin(id);
  }

  /// Enregistre [value] pour [field] dans le profil du jeu, sinon le global.
  /// À appeler dans [serialize].
  Future<void> record(PerfField field, Object? value) =>
      _record(_target(), field, value);

  /// De quoi enregistrer dans le profil visé, lu avant tout `await` :
  /// l'enregistrement aboutit même si le notifier a disparu entre-temps.
  _ProfileTarget _target() => (
    appId: state.appId,
    profiles: ref.read(perfProfilesProvider.notifier),
    loaded: ref.read(perfProfilesProvider.future),
    applier: ref.read(perfProfileApplierProvider),
  );

  Future<void> _record(_ProfileTarget target, PerfField field, Object? value) =>
      _recordFields(target, [(field, value)]);

  Future<void> _recordFields(
    _ProfileTarget target,
    List<(PerfField, Object?)> updates,
  ) async {
    if (updates.isEmpty) return;
    final (appId: id, profiles: notifier, :loaded, :applier) = target;
    final profiles = await loaded;
    for (final (field, value) in updates) {
      Log.perf.info(
        'profile ${id != null ? 'of "$id"' : 'global'}: '
        '${field.name} = $value',
      );
    }
    if (id != null) {
      var next = (profiles.apps[id] ?? GamePerfProfile.empty).withEnabled(
        enabled: true,
      );
      for (final (field, value) in updates) {
        next = next.withField(field, value);
      }
      await notifier.setApp(id, next);
      if (ref.mounted) state = state.copyWith(hasOverride: true);
    } else {
      var next = profiles.global;
      for (final (field, value) in updates) {
        next = next.withField(field, value);
      }
      await notifier.setGlobal(next);
    }
    for (final (field, _) in updates) {
      applier.markTouched(field);
    }
  }

  /// Un cran sur une ligne d'affichage ou d'overlay. Lève
  /// [DisplayPerfException] ou [PerfOverlayException].
  Future<void> adjust(QuickRow row, int direction) =>
      serialize(() => _adjust(row, direction));

  Future<void> _adjust(QuickRow row, int direction) async {
    final s = state;
    final display = _display;
    final hud = _overlay;
    final target = _target();
    switch (row) {
      case QuickRow.overlay:
        final current = s.overlay;
        if (current == null) return;
        const levels = PerfOverlayLevel.values;
        final next =
            levels[(current.index + direction + levels.length) % levels.length];
        await prepare();
        await hud.set(next);
        if (ref.mounted) state = state.copyWith(overlay: next);
        await _record(target, PerfField.perfOverlayLevel, next);
      case QuickRow.fpsLimit:
        final current = s.display.fpsLimit;
        if (current == null) return;
        final next = _nextPreset(
          fpsPresetsFor(s.display.screenRates),
          current,
          direction,
        );
        if (next == current) return;
        await prepare();
        final targetHz = targetRefreshRateForFps(
          next,
          s.display.screenRates,
          s.display.refreshRate,
        );
        final updateRefresh =
            targetHz != null && targetHz != s.display.refreshRate;
        try {
          await display.setFpsLimit(next);
          if (updateRefresh) {
            await display.setRefreshRate(targetHz);
          }
        } on Object {
          await _readLive();
          rethrow;
        }
        if (ref.mounted) {
          state = state.copyWith(
            display: _with(
              state.display,
              fpsLimit: next,
              refreshRate: updateRefresh ? targetHz : null,
            ),
          );
        }
        await _recordFields(target, [
          (PerfField.fpsLimit, next),
          if (updateRefresh) (PerfField.refreshRate, targetHz),
        ]);
      case QuickRow.scalingFilter:
        final current = s.display.scalingFilter;
        if (current == null) return;
        const filters = ScalingFilter.values;
        final next =
            filters[(current.index + direction + filters.length) %
                filters.length];
        await prepare();
        await display.setScalingFilter(next);
        if (ref.mounted) {
          state = state.copyWith(
            display: _with(state.display, scalingFilter: next),
          );
        }
        await _record(target, PerfField.scalingFilter, next);
      case QuickRow.sharpness:
        final current = s.display.sharpness;
        if (current == null) return;
        final next = (current + direction).clamp(
          0,
          DisplayPerfPort.maxSharpness,
        );
        if (next == current) return;
        await prepare();
        await display.setSharpness(next);
        if (ref.mounted) {
          state = state.copyWith(
            display: _with(state.display, sharpness: next),
          );
        }
        await _record(target, PerfField.sharpness, next);
      default:
        return;
    }
  }

  /// Un cran sur une option d'amélioration ajoutée au menu : dans le profil du
  /// jeu, sinon dans le profil global. Le jeu en cours suit si l'option le
  /// permet. Lève [EnhancementException].
  Future<void> adjustOption(EnhancementOption option, int direction) =>
      serialize(() async {
        // Tout est lu avant les `await` : le réglage s'enregistre même si le
        // notifier a disparu entre-temps.
        final id = state.appId;
        final notifier = ref.read(perfProfilesProvider.notifier);
        final session = ref.read(enhancementSessionProvider);
        final profiles = await ref.read(perfProfilesProvider.future);
        final previousGlobal = profiles.global;
        final previousApp = id == null ? null : profiles.apps[id];
        // Pas quickEnhancementsProvider, qui dépend de ce notifier.
        var values = EnhancementValues(profiles.activeGlobal.enhancements);
        if (id != null) {
          values = values.under(profiles.effectiveFor(id).enhancements);
        }
        final next = values.step(option, direction);
        Log.perf.info(
          'enhancement ${id != null ? 'of "$id"' : 'global'}: '
          '${option.key} = $next',
        );
        if (id != null) {
          await notifier.setGameEnhancement(id, option.key, next);
          if (ref.mounted) state = state.copyWith(hasOverride: true);
        } else {
          await notifier.setGlobalEnhancement(option.key, next);
        }
        if (!ref.mounted) return;
        try {
          await session.refresh();
        } on EnhancementException {
          if (id != null) {
            if (previousApp != null) {
              await notifier.setApp(id, previousApp);
            } else {
              await notifier.resetApp(id);
            }
            if (ref.mounted) {
              state = state.copyWith(
                hasOverride: previousApp != null && previousApp.enabled,
              );
            }
          } else {
            await notifier.setGlobal(previousGlobal);
          }
          rethrow;
        }
      });

  /// Preset suivant (ou précédent) sans retour à la ligne.
  static int _nextPreset(List<int> presets, int current, int direction) {
    if (direction > 0) {
      return presets.firstWhere((p) => p > current, orElse: () => current);
    }
    return presets.lastWhere((p) => p < current, orElse: () => current);
  }

  static DisplayPerfState _with(
    DisplayPerfState d, {
    int? fpsLimit,
    int? refreshRate,
    ScalingFilter? scalingFilter,
    int? sharpness,
  }) => DisplayPerfState(
    fpsLimit: fpsLimit ?? d.fpsLimit,
    refreshRate: refreshRate ?? d.refreshRate,
    scalingFilter: scalingFilter ?? d.scalingFilter,
    scalingMode: d.scalingMode,
    sharpness: sharpness ?? d.sharpness,
    allowTearing: d.allowTearing,
    vrs: d.vrs,
    screenRates: d.screenRates,
  );
}
