// Layer 3 — configuration model (§10).
//
// Pure, immutable data classes describing the user's config.toml. No I/O here;
// parsing/loading lives in config_loader.dart. Runtime fields (pid, pgid,
// con_id, state) are deliberately absent — those belong to the runtime
// registry (§6.3) and are never persisted.
//
// The single import of the model: one file per group of settings behind it.

export 'energy_preset.dart';
export 'energy_settings.dart';
export 'home_settings.dart';
export 'launcher_config.dart';
export 'menu.dart';
export 'session_settings.dart';
export 'settings.dart';
export 'sound_settings.dart';
export 'sources_settings.dart';
export 'status_bar_settings.dart';
export 'user_settings.dart';
