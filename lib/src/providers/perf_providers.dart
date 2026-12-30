// Réglages d'affichage et overlay de performance, Riverpod. Seul fichier qui
// choisit le backend ; les tests injectent un port factice.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/display_perf/application/linux_display_perf.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/linux_perf_overlay.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_profile_applier.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/gamescope/gamescope_session.dart';
import 'package:switch_launcher/src/gamescope/shared_x11_session.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/epp_providers.dart';
import 'package:switch_launcher/src/providers/hardware_tuning_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

String? _env(String name) {
  final v = Platform.environment[name];
  return v == null || v.isEmpty ? null : v;
}

DisplayPerfPort platformDisplayPerf({SharedX11Session? session}) {
  if (session != null) {
    return LinuxDisplayPerf(
      session: session,
      ownsSession: false,
      vrsConfigPath: _env('RADV_FORCE_VRS_CONFIG_FILE'),
    );
  }
  if (Platform.isLinux && isGamescopeSession(Platform.environment)) {
    return LinuxDisplayPerf(
      openSession: () => LinuxX11Session.open(watchEvents: false),
      vrsConfigPath: _env('RADV_FORCE_VRS_CONFIG_FILE'),
    );
  }
  return const UnsupportedDisplayPerf();
}

PerfOverlayPort platformPerfOverlay() {
  if (Platform.isLinux && _env('MANGOHUD_CONFIGFILE') != null) {
    return LinuxPerfOverlay(configPath: _env('MANGOHUD_CONFIGFILE'));
  }
  return const UnsupportedPerfOverlay();
}

/// Fabriques par défaut ; `test/flutter_test_config.dart` les remplace.
DisplayPerfPort Function() createDisplayPerfPort = platformDisplayPerf;
PerfOverlayPort Function() createPerfOverlayPort = platformPerfOverlay;

final displayPerfPortProvider = Provider<DisplayPerfPort>((ref) {
  final port = identical(createDisplayPerfPort, platformDisplayPerf)
      ? platformDisplayPerf(session: ref.watch(gamescopeRootX11Provider))
      : createDisplayPerfPort();
  ref.onDispose(port.dispose);
  return port;
});

final perfOverlayPortProvider = Provider<PerfOverlayPort>(
  (_) => createPerfOverlayPort(),
);

CpuTopologyPort platformCpuTopology() => Platform.isLinux
    ? const LinuxCpuTopology()
    : const UnsupportedCpuTopology();

final cpuTopologyPortProvider = Provider<CpuTopologyPort>(
  (_) => platformCpuTopology(),
);

final cpuTopologyProvider = FutureProvider<CpuTopology>(
  (ref) => ref.watch(cpuTopologyPortProvider).read(),
);

final perfProfileStoreProvider = Provider<PerfProfileStore>(
  (_) => PerfProfileStore.createDefault(),
);

/// Profils global et par jeu ; chaque modification est enregistrée.
final perfProfilesProvider =
    AsyncNotifierProvider<PerfProfilesNotifier, PerfProfiles>(
      PerfProfilesNotifier.new,
    );

class PerfProfilesNotifier extends AsyncNotifier<PerfProfiles> {
  late PerfProfileStore _store;

  /// Derniers profils, encore lisibles une fois le notifier disposé.
  PerfProfiles? _latest;

  @override
  Future<PerfProfiles> build() async {
    _latest = null;
    final store = _store = ref.read(perfProfileStoreProvider);
    var loaded = await store.read();
    if (!ref.mounted) return _latest = loaded;
    // Migration douce (une seule fois) : si le profil global n'a aucune
    // amélioration, reprendre celles de `[settings.enhancements]` sans bloquer
    // ni créer de dépendance circulaire sur `configProvider`.
    if (loaded.global.enhancements.isEmpty) {
      final legacy = ref.read(configProvider).value?.settings.enhancements;
      if (legacy != null && legacy.isNotEmpty) {
        loaded = loaded.withGlobal(
          GamePerfProfile(
            enhancements: legacy,
          ).over(loaded.global).withEnabled(enabled: loaded.global.enabled),
        );
        unawaited(_persist(loaded));
      }
    }
    return _latest = loaded;
  }

  Future<void> setGlobal(GamePerfProfile profile) =>
      _update((profiles) => profiles.withGlobal(profile));

  Future<void> setGlobalField(PerfField field, Object? value) =>
      _update((profiles) => profiles.withGlobalField(field, value));

  Future<void> setGlobalEnhancement(String key, String value) =>
      _update((profiles) => profiles.withGlobalEnhancement(key, value));

  Future<void> setApp(String appId, GamePerfProfile profile) =>
      _update((profiles) => profiles.withApp(appId, profile));

  Future<void> setGameField(String appId, PerfField field, Object? value) =>
      _update((profiles) => profiles.withGameField(appId, field, value));

  Future<void> clearGameField(String appId, PerfField field) =>
      _update((profiles) => profiles.withoutGameField(appId, field));

  Future<void> setGameEnhancement(String appId, String key, String value) =>
      _update((profiles) => profiles.withGameEnhancement(appId, key, value));

  Future<void> clearGameEnhancement(String appId, String key) =>
      _update((profiles) => profiles.withoutGameEnhancement(appId, key));

  /// « Réinitialiser sur le global ».
  Future<void> resetApp(String appId) =>
      _update((profiles) => profiles.withoutApp(appId));

  Future<void> _update(PerfProfiles Function(PerfProfiles) change) async {
    // Sans `ref` : l'écriture aboutit même si le notifier a disparu.
    final loaded = _latest ?? await future;
    final next = _latest = change(_latest ?? loaded);
    if (ref.mounted) state = AsyncData(next);
    await _persist(next);
  }

  Future<void> _persist(PerfProfiles next) async {
    try {
      await _store.write(next);
    } on StoreException catch (e) {
      // Valable pour cette exécution ; la prochaine modification réessaie.
      Log.perf.warning('perf profiles not saved', e);
      if (ref.mounted) {
        final strings = ref.read(stringsProvider);
        ref
            .read(toastProvider.notifier)
            .error(strings.labelled('Could not save performance profiles', e));
      }
    }
  }
}

final perfProfileApplierProvider = Provider<PerfProfileApplier>(
  (ref) => PerfProfileApplier(
    profiles: () async {
      if (!ref.mounted) return PerfProfiles.empty;
      return ref.read(perfProfilesProvider.future);
    },
    display: ref.read(displayPerfPortProvider),
    quick: ref.read(quickSettingsPortProvider),
    overlay: ref.read(perfOverlayPortProvider),
    epp: ref.read(eppPortProvider),
    cpuFreq: ref.read(cpuFreqPortProvider),
    apuPower: ref.read(apuPowerPortProvider),
    gpuClockRange: ref.read(gpuClockRangePortProvider),
    delay: ref.read(quickDelayProvider),
  ),
);
