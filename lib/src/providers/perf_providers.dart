// Réglages d'affichage et overlay de performance, Riverpod. Seul fichier qui
// choisit le backend ; les tests injectent un port factice.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/linux_display_perf.dart';
import 'package:switch_launcher/src/features/quick_menu/application/linux_perf_overlay.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_applier.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/gamescope/gamescope_session.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

String? _env(String name) {
  final v = Platform.environment[name];
  return v == null || v.isEmpty ? null : v;
}

DisplayPerfPort platformDisplayPerf() {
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
  final port = createDisplayPerfPort();
  ref.onDispose(port.dispose);
  return port;
});

final perfOverlayPortProvider = Provider<PerfOverlayPort>(
  (_) => createPerfOverlayPort(),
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
    return _latest = await store.read();
  }

  Future<void> setGlobal(GamePerfProfile profile) =>
      _update((profiles) => profiles.withGlobal(profile));

  Future<void> setApp(String appId, GamePerfProfile profile) =>
      _update((profiles) => profiles.withApp(appId, profile));

  /// « Réinitialiser sur le global ».
  Future<void> resetApp(String appId) =>
      _update((profiles) => profiles.withoutApp(appId));

  Future<void> _update(PerfProfiles Function(PerfProfiles) change) async {
    // Sans `ref` : l'écriture aboutit même si le notifier a disparu.
    final loaded = _latest ?? await future;
    final next = _latest = change(_latest ?? loaded);
    if (ref.mounted) state = AsyncData(next);
    try {
      await _store.write(next);
    } on StoreException catch (e) {
      // Valable pour cette exécution ; la prochaine modification réessaie.
      Log.perf.warning('perf profiles not saved', e);
    }
  }
}

final perfProfileApplierProvider = Provider<PerfProfileApplier>(
  (ref) => PerfProfileApplier(
    profiles: () => ref.read(perfProfilesProvider.future),
    display: ref.read(displayPerfPortProvider),
    quick: ref.read(quickSettingsPortProvider),
    overlay: ref.read(perfOverlayPortProvider),
    delay: ref.read(quickDelayProvider),
  ),
);
