// Onglet Performance du menu rapide : lit l'affichage et l'overlay à
// l'ouverture, applique chaque réglage tout de suite et l'enregistre dans le
// profil du jeu au premier plan, ou dans le global depuis l'accueil.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

final perfMenuProvider = NotifierProvider<PerfMenuNotifier, PerfMenuState>(
  PerfMenuNotifier.new,
);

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
        current.withEnabled(true).withField(field, value),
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
