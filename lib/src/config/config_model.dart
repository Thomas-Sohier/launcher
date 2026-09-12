// Layer 3 — configuration model (§10).
//
// Pure, immutable data classes describing the user's config.toml. No I/O here;
// parsing/loading lives in config_loader.dart. Runtime fields (pid, pgid,
// con_id, state) are deliberately absent — those belong to the runtime
// registry (§6.3) and are never persisted.

import 'dart:ui' show Color;

/// General app behaviour/capability of a launched entry (§6.11).
enum AppProfile { pausable, realtime, background }

/// What the Guide button does for an entry (§6.11).
enum GuideAction { pauseMenu, background, disconnect, close }

/// Windowing hint used only to bias PID↔window correlation (§6.4).
enum EntryType { native, x11 }

AppProfile _profileFrom(String? s) {
  switch (s) {
    case 'realtime':
      return AppProfile.realtime;
    case 'background':
      return AppProfile.background;
    case 'pausable':
    case null:
      return AppProfile.pausable;
    default:
      throw FormatException('Unknown profile: "$s"');
  }
}

GuideAction _guideActionFrom(String? s) {
  switch (s) {
    case 'background':
      return GuideAction.background;
    case 'disconnect':
      return GuideAction.disconnect;
    case 'close':
      return GuideAction.close;
    case 'pause_menu':
    case null:
      return GuideAction.pauseMenu;
    default:
      throw FormatException('Unknown guide_action: "$s"');
  }
}

EntryType _typeFrom(String? s) =>
    s == 'x11' ? EntryType.x11 : EntryType.native;

/// Parses "#RRGGBB" / "#AARRGGBB" into a [Color], defaulting to [fallback].
Color parseColor(String? hex, Color fallback) {
  if (hex == null) return fallback;
  var h = hex.trim();
  if (h.startsWith('#')) h = h.substring(1);
  if (h.length == 6) h = 'ff$h';
  if (h.length != 8) return fallback;
  final v = int.tryParse(h, radix: 16);
  return v == null ? fallback : Color(v);
}

/// One launchable application (§10 "Champs par entrée").
class MenuEntry {
  const MenuEntry({
    required this.id,
    required this.title,
    required this.exec,
    this.icon,
    this.selectedIcon,
    this.args = const [],
    this.cwd,
    this.fullscreen = true,
    this.type = EntryType.native,
    this.profile = AppProfile.pausable,
    this.guideAction = GuideAction.pauseMenu,
    this.badge,
    this.subtitle,
  });

  final String id; // stable, unique
  final String title;
  final String exec;
  final String? icon;
  final String? selectedIcon;
  final List<String> args;
  final String? cwd;
  final bool fullscreen;
  final EntryType type;
  final AppProfile profile;
  final GuideAction guideAction;

  /// Optional platform/category pill shown top-right of the tile (§5.1).
  final String? badge;

  /// Optional one-line tagline shown under the title inside the card
  /// (e.g. "Stream your PC"). Kept short and discreet.
  final String? subtitle;

  factory MenuEntry.fromMap(Map<String, dynamic> m) {
    final id = m['id'];
    final exec = m['exec'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('menu entry missing string "id"');
    }
    if (exec is! String || exec.isEmpty) {
      throw FormatException('entry "$id" missing "exec"');
    }
    return MenuEntry(
      id: id,
      title: (m['title'] as String?) ?? id,
      exec: exec,
      icon: m['icon'] as String?,
      selectedIcon: m['selected_icon'] as String?,
      args: (m['args'] as List?)?.map((e) => '$e').toList() ?? const [],
      cwd: (m['cwd'] as String?)?.isEmpty ?? true ? null : m['cwd'] as String,
      fullscreen: (m['fullscreen'] as bool?) ?? true,
      type: _typeFrom(m['type'] as String?),
      profile: _profileFrom(m['profile'] as String?),
      guideAction: _guideActionFrom(m['guide_action'] as String?),
      badge: m['badge'] as String?,
      subtitle: m['subtitle'] as String?,
    );
  }
}

/// A named row/section of entries (§5.1 tile row; dock sections group them).
class MenuSection {
  const MenuSection({required this.name, required this.entries});

  final String name;
  final List<MenuEntry> entries;

  factory MenuSection.fromMap(Map<String, dynamic> m) {
    final name = (m['name'] as String?) ?? 'Apps';
    final rawEntries = (m['entry'] as List?) ?? const [];
    final entries = rawEntries
        .map((e) => MenuEntry.fromMap((e as Map).cast<String, dynamic>()))
        .toList();
    return MenuSection(name: name, entries: entries);
  }
}

/// Global settings + theme hooks (§5.6, §10).
class Settings {
  const Settings({
    this.iconSize = 256,
    this.columns = 5,
    this.background,
    this.guideBinding = 'GAMEPAD_BTN_MODE',
    this.fallbackBindings = const [],
    this.accent = const Color(0xFF00E5FF), // cyan default (§5.4)
    this.cornerRadiusFraction = 0.14,
    this.tileAspectRatio = 1.6, // landscape cards (Switch-style covers)
    this.launchTimeout = const Duration(seconds: 8),
    this.closeTimeout = const Duration(seconds: 5),
    this.launcherWorkspace = 1,
    this.appWorkspace = 2,
    this.launcherAppId = 'fl_launcher',
    this.userName = 'Kiosk',
    this.showClock = true,
    this.showNetwork = true,
    this.overscanSafeAreaFraction = 0.05, // §5.3 TV overscan margin
    this.uiScale = 1.0, // global UI density multiplier (1.0 == auto, §5.3)
  });

  final int iconSize;
  final int columns;
  final String? background;
  final String guideBinding;
  final List<String> fallbackBindings;
  final Color accent;
  final double cornerRadiusFraction;
  final double tileAspectRatio;
  final Duration launchTimeout;
  final Duration closeTimeout;
  final int launcherWorkspace;
  final int appWorkspace;
  final String launcherAppId;
  final String userName;
  final bool showClock;
  final bool showNetwork;
  final double overscanSafeAreaFraction;

  /// Global UI density multiplier applied on top of the resolution-derived
  /// auto scale (see [ResponsiveMetrics]). 1.0 == pure auto; 1.1 == +10% on
  /// every dimension, 0.9 == -10%. The single knob that rescales the whole UI.
  final double uiScale;

  factory Settings.fromMap(Map<String, dynamic> m) {
    Duration ms(String key, Duration d) {
      final v = m[key];
      return v is int ? Duration(milliseconds: v) : d;
    }

    return Settings(
      iconSize: (m['icon_size'] as int?) ?? 256,
      columns: (m['columns'] as int?) ?? 5,
      background: m['background'] as String?,
      guideBinding: (m['guide_binding'] as String?) ?? 'GAMEPAD_BTN_MODE',
      fallbackBindings:
          (m['fallback_bindings'] as List?)?.map((e) => '$e').toList() ??
              const [],
      accent: parseColor(m['accent'] as String?, const Color(0xFF00E5FF)),
      cornerRadiusFraction:
          (m['corner_radius_fraction'] as num?)?.toDouble() ?? 0.14,
      tileAspectRatio: (m['tile_aspect_ratio'] as num?)?.toDouble() ?? 1.6,
      launchTimeout: ms('launch_timeout_ms', const Duration(seconds: 8)),
      closeTimeout: ms('close_timeout_ms', const Duration(seconds: 5)),
      launcherWorkspace: (m['launcher_workspace'] as int?) ?? 1,
      appWorkspace: (m['app_workspace'] as int?) ?? 2,
      launcherAppId: (m['launcher_app_id'] as String?) ?? 'fl_launcher',
      userName: (m['user_name'] as String?) ?? 'Kiosk',
      showClock: (m['show_clock'] as bool?) ?? true,
      showNetwork: (m['show_network'] as bool?) ?? true,
      overscanSafeAreaFraction:
          (m['overscan_safe_area_fraction'] as num?)?.toDouble() ?? 0.05,
      uiScale: (m['ui_scale'] as num?)?.toDouble() ?? 1.0,
    );
  }

  Settings copyWith({String? guideBinding, List<String>? fallbackBindings}) {
    return Settings(
      iconSize: iconSize,
      columns: columns,
      background: background,
      guideBinding: guideBinding ?? this.guideBinding,
      fallbackBindings: fallbackBindings ?? this.fallbackBindings,
      accent: accent,
      cornerRadiusFraction: cornerRadiusFraction,
      tileAspectRatio: tileAspectRatio,
      launchTimeout: launchTimeout,
      closeTimeout: closeTimeout,
      launcherWorkspace: launcherWorkspace,
      appWorkspace: appWorkspace,
      launcherAppId: launcherAppId,
      userName: userName,
      showClock: showClock,
      showNetwork: showNetwork,
      overscanSafeAreaFraction: overscanSafeAreaFraction,
      uiScale: uiScale,
    );
  }
}

/// The whole parsed configuration.
class LauncherConfig {
  const LauncherConfig({required this.settings, required this.sections});

  final Settings settings;
  final List<MenuSection> sections;

  /// Flattened list of every entry across sections.
  List<MenuEntry> get allEntries =>
      [for (final s in sections) ...s.entries];

  /// Returns a copy with the Guide binding updated (used after learning-mode
  /// re-assignment persists, §7), keeping every other field.
  LauncherConfig withGuideBinding(String encoded) => LauncherConfig(
        settings: settings.copyWith(guideBinding: encoded),
        sections: sections,
      );

  /// Looks up an entry by its stable id.
  MenuEntry? entryById(String id) {
    for (final s in sections) {
      for (final e in s.entries) {
        if (e.id == id) return e;
      }
    }
    return null;
  }

  factory LauncherConfig.fromMap(Map<String, dynamic> m) {
    final settings =
        Settings.fromMap((m['settings'] as Map?)?.cast<String, dynamic>() ?? {});
    final rawMenus = (m['menu'] as List?) ?? const [];
    final sections = rawMenus
        .map((e) => MenuSection.fromMap((e as Map).cast<String, dynamic>()))
        .toList();

    // Validate id uniqueness (§10: id stable et unique).
    final seen = <String>{};
    for (final e in [for (final s in sections) ...s.entries]) {
      if (!seen.add(e.id)) {
        throw FormatException('Duplicate entry id: "${e.id}"');
      }
    }
    return LauncherConfig(settings: settings, sections: sections);
  }
}
