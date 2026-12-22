// Onglet Performance du menu rapide : lit l'affichage et l'overlay à
// l'ouverture, applique chaque réglage tout de suite et l'enregistre dans le
// profil du jeu au premier plan, ou dans le global depuis l'accueil.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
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
/// par-dessus ceux des Paramètres.
final quickEnhancementsProvider = Provider<EnhancementValues>((ref) {
  final defaults = EnhancementValues(
    ref.watch(settingsProvider.select((s) => ValueMap(s.enhancements))),
  );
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
/// démarrage.
final quickPinObstacleProvider = Provider.family<String?, EnhancementOption>((
  ref,
  option,
) {
  final appId = ref.watch(perfMenuProvider.select((p) => p.appId));
  if (appId == null) return null;
  return ref
      .read(enhancementSessionProvider)
      .obstacle(option, appId, ref.watch(quickEnhancementsProvider));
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

  @override
  PerfMenuState build() => PerfMenuState.unavailable;

  Future<void> _tail = Future.value();

  /// Les réglages se suivent : deux appuis rapprochés partent chacun de la
  /// valeur laissée par le précédent, et s'enregistrent dans l'ordre.
  Future<void> serialize(Future<void> Function() job) {
    final run = _tail.then((_) => job());
    _tail = run.then<void>((_) {}, onError: (_) {});
    return run;
  }

  DisplayPerfPort get _display => ref.read(displayPerfPortProvider);
  PerfOverlayPort get _overlay => ref.read(perfOverlayPortProvider);

  /// Ouverture du menu : [appId] et [appTitle] du jeu au premier plan, nuls
  /// depuis l'accueil.
  Future<void> load({String? appId, String? appTitle}) async {
    final profiles = await ref.read(perfProfilesProvider.future);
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
    try {
      display = await _display.read();
    } on Object catch (e) {
      // Illisible : les lignes sont grisées.
      Log.perf.warning('display settings unreadable', e);
    }
    try {
      overlay = _overlay.isAvailable ? await _overlay.read() : null;
    } on Object catch (e) {
      Log.perf.warning('perf overlay unreadable', e);
    }
    state = PerfMenuState(
      display: display,
      overlay: overlay,
      overlayAvailable: _overlay.isAvailable,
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
    await ref.read(perfProfilesProvider.notifier).resetApp(id);
    final applier = ref.read(perfProfileApplierProvider);
    await applier.restore();
    await applier.apply(id);
    state = state.copyWith(hasOverride: false);
    await _readLive();
    await ref.read(enhancementSessionProvider).refresh();
  }

  /// À appeler avant d'écrire un réglage : le jeu en cours retient l'état
  /// d'avant pour le rétablir à sa fermeture.
  Future<void> prepare() async {
    final id = state.appId;
    if (id != null) await ref.read(perfProfileApplierProvider).begin(id);
  }

  /// Enregistre [value] pour [field] dans le profil du jeu, sinon le global.
  /// À appeler dans [serialize].
  Future<void> record(PerfField field, Object? value) async {
    final profiles = await ref.read(perfProfilesProvider.future);
    final notifier = ref.read(perfProfilesProvider.notifier);
    final id = state.appId;
    Log.perf.info(
      'profile ${id != null ? 'of "$id"' : 'global'}: '
      '${field.name} = $value',
    );
    if (id != null) {
      final current = profiles.apps[id] ?? GamePerfProfile.empty;
      await notifier.setApp(
        id,
        current.withEnabled(enabled: true).withField(field, value),
      );
      state = state.copyWith(hasOverride: true);
    } else {
      await notifier.setGlobal(profiles.global.withField(field, value));
    }
    ref.read(perfProfileApplierProvider).markTouched(field);
  }

  /// Un cran sur une ligne d'affichage ou d'overlay. Lève
  /// [DisplayPerfException] ou [PerfOverlayException].
  Future<void> adjust(QuickRow row, int direction) =>
      serialize(() => _adjust(row, direction));

  Future<void> _adjust(QuickRow row, int direction) async {
    final s = state;
    switch (row) {
      case QuickRow.overlay:
        final current = s.overlay;
        if (current == null) return;
        const levels = PerfOverlayLevel.values;
        final next =
            levels[(current.index + direction + levels.length) % levels.length];
        await prepare();
        await _overlay.set(next);
        state = state.copyWith(overlay: next);
        await record(PerfField.perfOverlayLevel, next);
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
        await _display.setFpsLimit(next);
        state = state.copyWith(display: _with(state.display, fpsLimit: next));
        await record(PerfField.fpsLimit, next);
      case QuickRow.scalingFilter:
        final current = s.display.scalingFilter;
        if (current == null) return;
        const filters = ScalingFilter.values;
        final next =
            filters[(current.index + direction + filters.length) %
                filters.length];
        await prepare();
        await _display.setScalingFilter(next);
        state = state.copyWith(
          display: _with(state.display, scalingFilter: next),
        );
        await record(PerfField.scalingFilter, next);
      case QuickRow.sharpness:
        final current = s.display.sharpness;
        if (current == null) return;
        final next = (current + direction).clamp(
          0,
          DisplayPerfPort.maxSharpness,
        );
        if (next == current) return;
        await prepare();
        await _display.setSharpness(next);
        state = state.copyWith(display: _with(state.display, sharpness: next));
        await record(PerfField.sharpness, next);
      default:
        return;
    }
  }

  /// Un cran sur une option d'amélioration ajoutée au menu : dans le profil du
  /// jeu, sinon dans les Paramètres. Le jeu en cours suit si l'option le
  /// permet. Lève [EnhancementException].
  Future<void> adjustOption(EnhancementOption option, int direction) =>
      serialize(() async {
        final id = state.appId;
        final profiles = await ref.read(perfProfilesProvider.future);
        // Pas quickEnhancementsProvider, qui dépend de ce notifier.
        var values = EnhancementValues(ref.read(settingsProvider).enhancements);
        if (id != null) {
          values = values.under(profiles.effectiveFor(id).enhancements);
        }
        final next = values.step(option, direction);
        Log.perf.info(
          'enhancement ${id != null ? 'of "$id"' : 'global'}: '
          '${option.key} = $next',
        );
        if (id != null) {
          final current = profiles.apps[id] ?? GamePerfProfile.empty;
          await ref
              .read(perfProfilesProvider.notifier)
              .setApp(
                id,
                current
                    .withEnabled(enabled: true)
                    .withEnhancement(option.key, next),
              );
          state = state.copyWith(hasOverride: true);
        } else {
          final settings = ref.read(settingsProvider);
          try {
            await ref
                .read(configProvider.notifier)
                .saveSettings(settings.withEnhancement(option.key, next));
          } on FileSystemException {
            throw const EnhancementException('Could not save setting');
          }
        }
        await ref.read(enhancementSessionProvider).refresh();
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
    ScalingFilter? scalingFilter,
    int? sharpness,
  }) => DisplayPerfState(
    fpsLimit: fpsLimit ?? d.fpsLimit,
    refreshRate: d.refreshRate,
    scalingFilter: scalingFilter ?? d.scalingFilter,
    scalingMode: d.scalingMode,
    sharpness: sharpness ?? d.sharpness,
    allowTearing: d.allowTearing,
    vrs: d.vrs,
    screenRates: d.screenRates,
  );
}
