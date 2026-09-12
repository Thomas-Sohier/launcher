// Config service layer, Riverpod-wrapped (§10).
//
// [configLoaderProvider] injects the plain [ConfigLoader] I/O service so tests
// can override it with a fixture path. [ConfigNotifier] owns the parsed config
// as async state: it seeds a default file on first run, loads it, and persists a
// re-learned Guide binding in place — updating its own state so every watcher
// (settings screen, input bindings) reacts without a manual reload.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/config_loader.dart';
import '../config/config_model.dart';
import '../input/binding.dart';
import '../ui/theme.dart';

/// Minimal default config seeded on first run if none exists.
const String kDefaultConfig = '''
[settings]
user_name = "Kiosk"
accent = "#00E5FF"
guide_binding = "GAMEPAD_BTN_MODE"

[[menu]]
name = "Apps"
''';

/// The config file I/O service (path resolution, TOML parse, targeted writes).
/// Overridable in tests with an explicit fixture path.
final configLoaderProvider = Provider<ConfigLoader>((ref) => ConfigLoader());

/// The parsed launcher config as async state, source of truth for settings and
/// menu sections. Seeds a default on first run.
final configProvider =
    AsyncNotifierProvider<ConfigNotifier, LauncherConfig>(ConfigNotifier.new);

class ConfigNotifier extends AsyncNotifier<LauncherConfig> {
  ConfigLoader get _loader => ref.read(configLoaderProvider);

  @override
  Future<LauncherConfig> build() async {
    await _loader.seedIfMissing(kDefaultConfig);
    return _loader.load();
  }

  /// Persists a newly learned Guide binding (touching only the relevant TOML
  /// line, §7) and reflects it in state so dependents rebuild.
  Future<void> saveGuideBinding(Binding learned) async {
    await _loader.saveGuideBinding(learned.encode());
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.withGuideBinding(learned.encode()));
  }
}

/// Just the [Settings] slice — most widgets only need this, not the full config.
final settingsProvider = Provider<Settings>((ref) {
  return ref.watch(configProvider).requireValue.settings;
});

/// The menu sections (home grid content).
final sectionsProvider = Provider<List<MenuSection>>((ref) {
  return ref.watch(configProvider).requireValue.sections;
});

/// Theme derived from the accent/user settings.
final themeProvider = Provider<LauncherTheme>((ref) {
  return LauncherTheme(ref.watch(settingsProvider));
});

/// Directory relative icons resolve against — the config file's own folder.
final assetsRootProvider = Provider<String>((ref) {
  final path = ref.watch(configLoaderProvider).configPath;
  return path.substring(0, path.lastIndexOf('/'));
});
