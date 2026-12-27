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

  /// Fréquences d'écran proposées ; 0 = dynamique, au choix de gamescope.
  static List<int> refreshPresetsFor(List<int> screenRates) => [
    0,
    ...{...screenRates}.toList()..sort(),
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
      // Un profil de jeu mis de côté : le profil par défaut est en vigueur.
      scope: override != null && !override.enabled
          ? PerfScope.defaults
          : PerfScope.game,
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
    final own = await ref.read(perfProfileApplierProvider).settingsUnderHome();
    if (!ref.mounted) return;
    state = PerfMenuState(
      display: _with(
        display,
        fpsLimit: display.fpsLimit == null ? null : own.fpsLimit,
        refreshRate: display.refreshRate == null ? null : own.refreshRate,
      ),
      overlay: overlay,
      overlayAvailable: hud.isAvailable,
      appId: state.appId,
      appTitle: state.appTitle,
      hasOverride: state.hasOverride,
      scope: state.scope,
    );
  }

  /// Met en vigueur le profil par défaut ou celui du jeu au premier plan, qui
  /// reçoit alors les modifications. Le profil du jeu est mis de côté, jamais
  /// effacé. Renvoie les réglages refusés.
  Future<List<PerfField>> setScope(PerfScope scope) async {
    var failed = const <PerfField>[];
    await serialize(() async {
      final id = state.appId;
      if (id == null || state.scope == scope) return;
      final applier = ref.read(perfProfileApplierProvider);
      final session = ref.read(enhancementSessionProvider);
      final notifier = ref.read(perfProfilesProvider.notifier);
      final profiles = await ref.read(perfProfilesProvider.future);
      await applier.begin(id);
      final own = profiles.apps[id] ?? GamePerfProfile.empty;
      final restored = scope == PerfScope.game;
      if (restored && own.isEmpty && own.enhancements.isEmpty) {
        await notifier.resetApp(id);
      } else {
        await notifier.setApp(id, own.withEnabled(enabled: restored));
      }
      if (ref.mounted) {
        state = state.copyWith(
          scope: scope,
          hasOverride: restored && !(own.isEmpty && own.enhancements.isEmpty),
        );
      }
      failed = await applier.reapply(id);
      if (!ref.mounted) return;
      await _readLive();
      if (ref.mounted) await session.refresh();
    });
    return failed;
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
    appId: state.targetAppId,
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
    final display = state.display;
    T cycle<T>(List<T> values, T current) =>
        values[(values.indexOf(current) + direction) % values.length];
    final Object? next = switch (row) {
      QuickRow.overlay => switch (state.overlay) {
        null => null,
        final level => cycle(PerfOverlayLevel.values, level),
      },
      QuickRow.scalingFilter => switch (display.scalingFilter) {
        null => null,
        final filter => cycle(ScalingFilter.values, filter),
      },
      QuickRow.halfRateShading => switch (display.vrs) {
        null => null,
        VrsMode.off => VrsMode.x2,
        VrsMode.x2 => VrsMode.off,
      },
      QuickRow.fpsLimit => switch (display.fpsLimit) {
        null => null,
        final fps => _nextPreset(
          fpsPresetsFor(display.screenRates),
          fps,
          direction,
        ),
      },
      QuickRow.refreshRate => switch (display.refreshRate) {
        null => null,
        final hz => _nextPreset(
          refreshPresetsFor(display.screenRates),
          hz,
          direction,
        ),
      },
      QuickRow.sharpness => switch (display.sharpness) {
        null => null,
        final level => (level + direction).clamp(
          0,
          DisplayPerfPort.maxSharpness,
        ),
      },
      _ => null,
    };
    if (next != null && next != _current(row)) await _set(row, next);
  }

  Object? _current(QuickRow row) => switch (row) {
    QuickRow.overlay => state.overlay,
    QuickRow.scalingFilter => state.display.scalingFilter,
    QuickRow.halfRateShading => state.display.vrs,
    QuickRow.fpsLimit => state.display.fpsLimit,
    QuickRow.refreshRate => state.display.refreshRate,
    QuickRow.sharpness => state.display.sharpness,
    _ => null,
  };

  /// Donne à [row] une valeur choisie directement (segment touché). Lève comme
  /// [adjust].
  Future<void> select(QuickRow row, Object value) => serialize(() async {
    final current = _current(row);
    if (current != null && current != value) await _set(row, value);
  });

  /// Montre une netteté sans l'écrire, pendant que le doigt glisse.
  void previewSharpness(int level) => state = state.copyWith(
    display: _with(
      state.display,
      sharpness: level.clamp(0, DisplayPerfPort.maxSharpness),
    ),
  );

  /// Écrit la netteté où le doigt s'est arrêté.
  Future<void> commitSharpness(int level) => serialize(
    () =>
        _set(QuickRow.sharpness, level.clamp(0, DisplayPerfPort.maxSharpness)),
  );

  /// Écrit [value], puis l'enregistre une fois acceptée. Un refus relit l'état
  /// réel et remonte.
  Future<void> _set(QuickRow row, Object value) async {
    final display = _display;
    final hud = _overlay;
    final target = _target();
    final shown = state.display;
    await prepare();
    int? pairedRate;
    try {
      switch (value) {
        case final PerfOverlayLevel level:
          await hud.set(level);
        case final ScalingFilter filter:
          await display.setScalingFilter(filter);
        case final VrsMode mode:
          await display.setVrs(mode);
        case final int hz when row == QuickRow.refreshRate:
          await display.setRefreshRate(hz);
        case final int level when row == QuickRow.sharpness:
          await display.setSharpness(level);
        case final int fps when row == QuickRow.fpsLimit:
          final hz = targetRefreshRateForFps(
            fps,
            shown.screenRates,
            shown.refreshRate,
          );
          await display.setFpsLimit(fps);
          if (hz != null && hz != shown.refreshRate) {
            await display.setRefreshRate(pairedRate = hz);
          }
        default:
          return;
      }
    } on Object {
      if (ref.mounted) await _readLive();
      rethrow;
    }
    if (ref.mounted) {
      state = state.copyWith(
        overlay: value is PerfOverlayLevel ? value : null,
        display: _with(
          state.display,
          fpsLimit: row == QuickRow.fpsLimit ? value as int : null,
          refreshRate: row == QuickRow.refreshRate ? value as int : pairedRate,
          sharpness: row == QuickRow.sharpness ? value as int : null,
          scalingFilter: value is ScalingFilter ? value : null,
          vrs: value is VrsMode ? value : null,
        ),
      );
    }
    await _recordFields(target, [
      (
        switch (row) {
          QuickRow.overlay => PerfField.perfOverlayLevel,
          QuickRow.scalingFilter => PerfField.scalingFilter,
          QuickRow.halfRateShading => PerfField.vrs,
          QuickRow.refreshRate => PerfField.refreshRate,
          QuickRow.sharpness => PerfField.sharpness,
          _ => PerfField.fpsLimit,
        },
        value,
      ),
      if (pairedRate != null) (PerfField.refreshRate, pairedRate),
    ]);
  }

  /// Un cran sur une option d'amélioration ajoutée au menu : dans le profil du
  /// jeu, sinon dans le profil global. Le jeu en cours suit si l'option le
  /// permet. Lève [EnhancementException].
  Future<void> adjustOption(EnhancementOption option, int direction) =>
      _changeOption(option, (values) => values.step(option, direction));

  /// Donne à [option] le choix [id]. Lève comme [adjustOption].
  Future<void> selectOption(EnhancementOption option, String id) =>
      _changeOption(option, (_) => id);

  Future<void> _changeOption(
    EnhancementOption option,
    String Function(EnhancementValues values) choose,
  ) => serialize(() async {
    // Tout est lu avant les `await` : le réglage s'enregistre même si le
    // notifier a disparu entre-temps.
    final id = state.targetAppId;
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
    final next = choose(values);
    if (next == values[option]) return;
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
    VrsMode? vrs,
  }) => DisplayPerfState(
    fpsLimit: fpsLimit ?? d.fpsLimit,
    refreshRate: refreshRate ?? d.refreshRate,
    scalingFilter: scalingFilter ?? d.scalingFilter,
    scalingMode: d.scalingMode,
    sharpness: sharpness ?? d.sharpness,
    allowTearing: d.allowTearing,
    vrs: vrs ?? d.vrs,
    screenRates: d.screenRates,
  );
}
