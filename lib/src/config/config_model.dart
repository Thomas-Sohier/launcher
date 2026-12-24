// Layer 3 — configuration model (§10).
//
// Pure, immutable data classes describing the user's config.toml. No I/O here;
// parsing/loading lives in config_loader.dart. Runtime fields (pid, pgid,
// con_id, state) are deliberately absent — those belong to the runtime
// registry (§6.3) and are never persisted.

import 'dart:ui' show Color;
import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/led/application/led_port.dart';
import 'package:switch_launcher/src/features/rumble/application/rumble_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

export 'package:switch_launcher/src/features/catalog/models/catalog_application.dart'
    show AppProfile, GuideAction, HomeOrder;
export 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart'
    show GamepadTarget;
export 'package:switch_launcher/src/features/led/application/led_port.dart'
    show LedMode;
export 'package:switch_launcher/src/features/rumble/application/rumble_port.dart'
    show RumbleIntensity;

AppProfile _profileFrom(String? s, String entryId) {
  switch (s) {
    case 'realtime':
      return AppProfile.realtime;
    case 'background':
      return AppProfile.background;
    case 'pausable':
    case null:
      return AppProfile.pausable;
    default:
      Log.config.warning(
        'Unknown profile "$s" for entry "$entryId". Defaulting to "pausable".',
      );
      return AppProfile.pausable;
  }
}

GuideAction _guideActionFrom(String? s, String entryId) {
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
    case 'open_menu':
      return GuideAction.openMenu;
    default:
      Log.config.warning(
        'Unknown guide_action "$s" for entry "$entryId". Defaulting to "pause_menu".',
      );
      return GuideAction.pauseMenu;
  }
}

/// Status bar clock: `clock_format = "24h" | "12h"`.
enum ClockFormat { h24, h12 }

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
@immutable
class MenuEntry implements CatalogApplication {
  const MenuEntry({
    required this.id,
    required this.title,
    required this.exec,
    this.icon,
    List<String> args = const [],
    this.cwd,
    this.fullscreen = true,
    this.profile = AppProfile.pausable,
    this.guideAction = GuideAction.pauseMenu,
    this.badge,
    this.subtitle,
  }) : _args = args;

  @override
  final String id;
  @override
  final String title;
  final String exec;
  final String? icon;
  final List<String> _args;
  List<String> get args => List.unmodifiable(_args);
  final String? cwd;
  final bool fullscreen;
  final AppProfile profile;
  final GuideAction guideAction;
  @override
  final String? badge;
  @override
  final String? subtitle;

  @override
  Uri? get artwork => switch (icon) {
    null || '' => null,
    final uri when uri.startsWith('file:') => Uri.parse(uri),
    // A path, not a URI: spaces, `#` and `%` are part of the name.
    final path => Uri.file(path),
  };

  /// The nullable fields are dropped with their `clear…` flag.
  MenuEntry copyWith({
    String? title,
    String? exec,
    String? icon,
    bool clearIcon = false,
    List<String>? args,
    String? cwd,
    bool clearCwd = false,
    bool? fullscreen,
    AppProfile? profile,
    GuideAction? guideAction,
    String? badge,
    bool clearBadge = false,
    String? subtitle,
    bool clearSubtitle = false,
  }) => MenuEntry(
    id: id,
    title: title ?? this.title,
    exec: exec ?? this.exec,
    icon: clearIcon ? null : icon ?? this.icon,
    args: args ?? _args,
    cwd: clearCwd ? null : cwd ?? this.cwd,
    fullscreen: fullscreen ?? this.fullscreen,
    profile: profile ?? this.profile,
    guideAction: guideAction ?? this.guideAction,
    badge: clearBadge ? null : badge ?? this.badge,
    subtitle: clearSubtitle ? null : subtitle ?? this.subtitle,
  );

  @override
  CatalogSource get source =>
      const CatalogSource(kind: CatalogSourceKind.local);

  @override
  ApplicationLaunchSpec get launchSpec => ApplicationLaunchSpec(
    executable: exec,
    arguments: args,
    cwd: cwd,
    fullscreen: fullscreen,
    profile: profile,
    guideAction: guideAction,
  );

  factory MenuEntry.fromMap(Map<String, dynamic> m) {
    final id = m['id'];
    final exec = m['exec'];
    if (id is! String || id.isEmpty) {
      throw const FormatException(
        'Menu entry is missing mandatory string "id"',
      );
    }
    if (exec is! String || exec.isEmpty) {
      throw FormatException('Entry "$id" is missing mandatory "exec" command');
    }

    final rawArgs = m['args'];
    final args = rawArgs is List
        ? List<String>.unmodifiable(rawArgs.map((e) => '$e'))
        : const <String>[];

    return MenuEntry(
      id: id,
      title: (m['title'] as String?)?.trim().isNotEmpty == true
          ? (m['title'] as String).trim()
          : id,
      exec: exec,
      icon: m['icon'] as String?,
      args: args,
      cwd: (m['cwd'] as String?)?.isEmpty ?? true ? null : m['cwd'] as String,
      fullscreen: (m['fullscreen'] as bool?) ?? true,
      profile: _profileFrom(m['profile'] as String?, id),
      guideAction: _guideActionFrom(m['guide_action'] as String?, id),
      badge: m['badge'] as String?,
      subtitle: m['subtitle'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'exec': exec,
      if (icon != null) 'icon': icon,
      if (args.isNotEmpty) 'args': args,
      if (cwd != null) 'cwd': cwd,
      'fullscreen': fullscreen,
      'profile': switch (profile) {
        AppProfile.pausable => 'pausable',
        AppProfile.realtime => 'realtime',
        AppProfile.background => 'background',
      },
      'guide_action': switch (guideAction) {
        GuideAction.pauseMenu => 'pause_menu',
        GuideAction.openMenu => 'open_menu',
        GuideAction.background => 'background',
        GuideAction.disconnect => 'disconnect',
        GuideAction.close => 'close',
      },
      if (badge != null) 'badge': badge,
      if (subtitle != null) 'subtitle': subtitle,
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MenuEntry &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          exec == other.exec &&
          icon == other.icon &&
          listEquals(args, other.args) &&
          cwd == other.cwd &&
          fullscreen == other.fullscreen &&
          profile == other.profile &&
          guideAction == other.guideAction &&
          badge == other.badge &&
          subtitle == other.subtitle;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    exec,
    icon,
    Object.hashAll(args),
    cwd,
    fullscreen,
    profile,
    guideAction,
    badge,
    subtitle,
  );
}

/// A named row/section of entries (§5.1 tile row; dock sections group them).
@immutable
class MenuSection implements CatalogSection {
  const MenuSection({required this.name, required this.entries});

  @override
  final String name;
  @override
  final List<MenuEntry> entries;

  factory MenuSection.fromMap(Map<String, dynamic> m) {
    final name = (m['name'] as String?) ?? 'Apps';
    final rawEntries = (m['entry'] as List?) ?? const [];
    final entries = List<MenuEntry>.unmodifiable(
      rawEntries.map(
        (e) => MenuEntry.fromMap((e as Map).cast<String, dynamic>()),
      ),
    );
    return MenuSection(name: name, entries: entries);
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'entry': entries.map((e) => e.toMap()).toList(growable: false),
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MenuSection &&
          runtimeType == other.runtimeType &&
          name == other.name &&
          listEquals(entries, other.entries);

  @override
  int get hashCode => Object.hash(name, Object.hashAll(entries));
}

/// Global settings + theme hooks (§5.6, §10).
@immutable
class Settings {
  const Settings({
    this.background,
    this.guideBinding = 'GAMEPAD_BTN_MODE',
    List<String> fallbackBindings = const [],
    this.accent = const Color(0xFF00E5FF),
    this.cornerRadiusFraction = 0.012,
    this.tileAspectRatio = 1.0,
    this.launchTimeout = const Duration(seconds: 8),
    this.closeTimeout = const Duration(seconds: 5),
    this.launcherWorkspace = 1,
    this.appWorkspace = 2,
    this.launcherAppId = 'fl_launcher',
    this.userName = 'Kiosk',
    this.avatar,
    this.showClock = true,
    this.showNetwork = true,
    this.showBattery = true,
    this.showDesktopButton = true,
    this.clockFormat = ClockFormat.h24,
    this.showDate = false,
    this.showControllerBattery = true,
    this.overscanSafeAreaFraction = 0.05,
    this.uiScale = 1.0,
    Set<String> folderSources = const {},
    Set<String> hiddenEntryIds = const {},
    List<String> favoriteEntries = const [],
    List<String> gameFolders = const [],
    this.homeOrder = HomeOrder.recent,
    this.homeRowLimit = defaultHomeRowLimit,
    this.homeFilters = false,
    this.gridColumns = defaultGridColumns,
    this.exeRunner = '',
    this.steamSource = true,
    this.flatpakSource = true,
    this.desktopSource = false,
    this.emulationSource = true,
    this.closeSteamAfterGame = true,
    Map<String, String> enhancements = const {},
    List<String> quickPins = defaultQuickPins,
    this.language = 'auto',
    this.animations = true,
    this.soundEffects = true,
    this.soundVolume = 0.7,
    this.soundDevice = 'default',
    this.screenOffMinutes = defaultScreenOffMinutes,
    this.autoSleepMinutes = defaultAutoSleepMinutes,
    this.ledMode = LedMode.accent,
    this.rumbleIntensity = RumbleIntensity.high,
    this.lowBatteryWarningPercent = defaultLowBatteryWarningPercent,
    this.lowControllerBatteryWarningPercent =
        defaultLowControllerBatteryWarningPercent,
    this.batteryEcoEnabled = false,
    this.batteryEcoThresholdPercent = defaultBatteryEcoThresholdPercent,
    this.batteryEcoTdpWatts = defaultBatteryEcoTdpWatts,
    this.batteryEcoFpsLimit = defaultBatteryEcoFpsLimit,
    this.acBatteryProfileEnabled = true,
    this.acTdpWatts = defaultAcTdpWatts,
    this.acRefreshRate = defaultAcRefreshRate,
    this.batteryTdpWatts = defaultBatteryTdpWatts,
    this.batteryRefreshRate = defaultBatteryRefreshRate,
    this.targetGamepad = GamepadTarget.xb360,
    this.smartDockEnabled = false,
    this.quickMenuComplete = false,
  }) : _fallbackBindings = fallbackBindings,
       _folderSources = folderSources,
       _hiddenEntryIds = hiddenEntryIds,
       _favoriteEntries = favoriteEntries,
       _gameFolders = gameFolders,
       _enhancements = enhancements,
       _quickPins = quickPins;

  final String? background;
  final String guideBinding;
  final List<String> _fallbackBindings;
  List<String> get fallbackBindings => List.unmodifiable(_fallbackBindings);
  final Color accent;
  final double cornerRadiusFraction;
  final double tileAspectRatio;
  final Duration launchTimeout;
  final Duration closeTimeout;
  final int launcherWorkspace;
  final int appWorkspace;
  final String launcherAppId;
  final String userName;

  /// Profile picture of [userName]: a `#RRGGBB` colour or a path to a picture,
  /// relative to the config file; null derives the colour from the name.
  /// Read by `features/profile/models/profile_avatar.dart`, set in Settings ›
  /// Profile.
  final String? avatar;
  final bool showClock;
  final bool showNetwork;

  /// The machine's own battery (hidden anyway when there is none).
  final bool showBattery;

  /// The dock's Desktop button (shown only where a desktop session exists).
  final bool showDesktopButton;

  /// 24-hour or 12-hour clock in the status bar.
  final ClockFormat clockFormat;

  /// Short date ("jeu. 22 oct.") next to the profile picture, on the left.
  final bool showDate;

  /// Battery of the wireless controllers, left of the clock.
  final bool showControllerBattery;
  final double overscanSafeAreaFraction;

  /// Size of the whole interface on top of the screen-height scaling, from
  /// [minUiScale] to [maxUiScale] (1 = 100 %). Set in Settings › Appearance.
  final double uiScale;
  static const minUiScale = .75;
  static const maxUiScale = 1.5;
  final Set<String> _folderSources;
  Set<String> get folderSources => Set.unmodifiable(_folderSources);

  /// Node ids (`local:<id>`) removed from the home
  /// list through the tile Options menu. The catalogue skips them; the
  /// configuration keeps the entry, so deleting `hidden_entries` restores it.
  final Set<String> _hiddenEntryIds;
  Set<String> get hiddenEntryIds => Set.unmodifiable(_hiddenEntryIds);

  /// Node ids pinned into the favourites row with `Y` on a home tile. The
  /// order is the order they were added, so the row does not shuffle when the
  /// catalogue is refreshed; a folder is never a favourite.
  final List<String> _favoriteEntries;
  List<String> get favoriteEntries => List.unmodifiable(_favoriteEntries);

  /// Folders picked in Settings → Games. Every game executable found below
  /// them gets a tile; the order is the order they were added.
  final List<String> _gameFolders;
  List<String> get gameFolders => List.unmodifiable(_gameFolders);

  /// Order of the home rows, folders and favourites. [HomeOrder.config] keeps
  /// the configuration order; the launch history is still recorded, so going
  /// back to [HomeOrder.recent] loses nothing.
  final HomeOrder homeOrder;

  /// Tiles a home row shows before the "All software" tile takes over,
  /// between [minHomeRowLimit] and [maxHomeRowLimit]. Set in Settings with the
  /// arrows.
  final int homeRowLimit;
  static const defaultHomeRowLimit = 12;
  static const minHomeRowLimit = 6;
  static const maxHomeRowLimit = 100;

  /// When `false`, the home screen shows a single unified "All" row instead
  /// of per-source L/R filter rows (`home_filters`).
  final bool homeFilters;

  /// Columns of the open-folder grid (and of "All software"), between
  /// [minGridColumns] and [maxGridColumns]. Set in Settings with the arrows.
  final int gridColumns;
  static const defaultGridColumns = 5;
  static const minGridColumns = 3;
  static const maxGridColumns = 10;

  /// What runs a Windows executable on Linux (`wine`, `umu-run`…). Empty:
  /// `.exe` files are not games there. Ignored on other platforms.
  final String exeRunner;

  /// Installed-application sources shown in the catalogue (`source_steam`,
  /// `source_flatpak`, `source_desktop`, `source_emulation`). `.desktop` entries are off by
  /// default: a desktop install lists dozens of system tools.
  final bool steamSource;
  final bool flatpakSource;
  final bool desktopSource;
  final bool emulationSource;

  /// Quit the Steam client once the game it started has exited
  /// (`close_steam_after_game`). Steam is only ever started on demand.
  final bool closeSteamAfterGame;

  /// Choices of Settings › Graphics (`[settings.enhancements]`), by option
  /// key; what they mean is in `features/enhancements/`. A game profile may
  /// override them.
  final Map<String, String> _enhancements;
  Map<String, String> get enhancements => Map.unmodifiable(_enhancements);

  /// Option keys added to the quick menu, in the order they were
  /// (`quick_pins`).
  final List<String> _quickPins;
  List<String> get quickPins => List.unmodifiable(_quickPins);
  static const defaultQuickPins = ['mako_output'];

  final String language;

  /// Navigation sounds (§5.4), synthesised and played through ALSA.
  /// Micro-animations of the interface; false also when the system asks to
  /// disable them.
  final bool animations;

  final bool soundEffects;

  /// Linear gain of the navigation sounds, from 0 to 1.
  final double soundVolume;

  /// ALSA PCM the sounds are played on; read once at startup.
  final String soundDevice;

  /// Idle minutes on the home before the screen goes off (`screen_off_minutes`,
  /// 0 = never), one of [screenOffChoices]. Only where the launcher blanks the
  /// screen itself (dedicated gamescope session).
  final int screenOffMinutes;
  static const defaultScreenOffMinutes = 5;
  static const screenOffChoices = [0, 2, 5, 10, 15, 30];

  /// A hand-written value snaps to the nearest offered delay.
  static int _screenOffFrom(Object? value) {
    if (value is! num || value < 0) return defaultScreenOffMinutes;
    if (value == 0) return 0;
    return screenOffChoices
        .skip(1)
        .reduce((a, b) => (a - value).abs() <= (b - value).abs() ? a : b);
  }

  /// Minutes after screen-off before entering suspend (`s2idle`) while on
  /// battery (`auto_sleep_minutes`, 0 = never), one of [autoSleepChoices].
  final int autoSleepMinutes;
  static const defaultAutoSleepMinutes = 0;
  static const autoSleepChoices = [0, 15, 30];

  static int _autoSleepFrom(Object? value) {
    if (value is! num || value <= 0) return defaultAutoSleepMinutes;
    return autoSleepChoices
        .skip(1)
        .reduce((a, b) => (a - value).abs() <= (b - value).abs() ? a : b);
  }

  /// Joystick ring LED mode (`led_mode`: `off`, `accent`, `white`).
  final LedMode ledMode;

  /// Controller rumble intensity (`rumble_intensity`: `off`, `low`, `medium`, `high`).
  final RumbleIntensity rumbleIntensity;

  /// Battery level triggering the low-battery warning
  /// (`low_battery_warning_percent`, 0 = off), one of
  /// [lowBatteryWarningChoices].
  final int lowBatteryWarningPercent;
  static const defaultLowBatteryWarningPercent = 15;
  static const lowBatteryWarningChoices = [0, 5, 10, 15, 20, 25];

  /// Controller battery level triggering the low-battery warning
  /// (`low_controller_battery_warning_percent`, 0 = off), one of
  /// [lowBatteryWarningChoices].
  final int lowControllerBatteryWarningPercent;
  static const defaultLowControllerBatteryWarningPercent = 25;

  static int _lowBatteryWarningFrom(
    Object? value, {
    int fallback = defaultLowBatteryWarningPercent,
  }) {
    if (value is! num || value < 0) return fallback;
    if (value == 0) return 0;
    return lowBatteryWarningChoices
        .skip(1)
        .reduce((a, b) => (a - value).abs() <= (b - value).abs() ? a : b);
  }

  /// Automatic Battery Eco Max mode when battery gets low
  /// (`battery_eco_enabled`).
  final bool batteryEcoEnabled;

  /// Battery percentage activating automatic eco mode
  /// (`battery_eco_threshold_percent`), clamped to 5..30 % in steps of 5.
  final int batteryEcoThresholdPercent;
  static const defaultBatteryEcoThresholdPercent = 15;
  static const minBatteryEcoThresholdPercent = 5;
  static const maxBatteryEcoThresholdPercent = 30;

  static int _ecoThresholdFrom(Object? value) {
    if (value is! num) return defaultBatteryEcoThresholdPercent;
    final clamped = value.clamp(
      minBatteryEcoThresholdPercent,
      maxBatteryEcoThresholdPercent,
    );
    return ((clamped / 5).round() * 5).clamp(
      minBatteryEcoThresholdPercent,
      maxBatteryEcoThresholdPercent,
    );
  }

  /// Transient TDP ceiling (W) in automatic eco mode
  /// (`battery_eco_tdp_watts`), clamped to 5..15 W.
  final int batteryEcoTdpWatts;
  static const defaultBatteryEcoTdpWatts = 10;
  static const minBatteryEcoTdpWatts = 5;
  static const maxBatteryEcoTdpWatts = 15;

  /// Transient FPS ceiling in automatic eco mode (`battery_eco_fps_limit`),
  /// one of [batteryEcoFpsChoices].
  final int batteryEcoFpsLimit;
  static const defaultBatteryEcoFpsLimit = 30;
  static const batteryEcoFpsChoices = [30, 40, 45, 60];

  static int _ecoFpsFrom(Object? value) {
    if (value is! num || value <= 0) return defaultBatteryEcoFpsLimit;
    return batteryEcoFpsChoices.reduce(
      (a, b) => (a - value).abs() <= (b - value).abs() ? a : b,
    );
  }

  /// Automatic AC vs Battery performance profile switching
  /// (`ac_battery_profile_enabled`).
  final bool acBatteryProfileEnabled;

  /// Transient TDP target (W) on AC power (`ac_tdp_watts`), clamped to 5..30 W.
  final int acTdpWatts;
  static const defaultAcTdpWatts = 25;
  static const minPowerSourceTdpWatts = 5;
  static const maxPowerSourceTdpWatts = 30;

  /// Transient refresh rate (Hz) on AC power (`ac_refresh_rate`).
  final int acRefreshRate;
  static const defaultAcRefreshRate = 144;
  static const powerSourceRefreshChoices = [60, 144];

  /// Transient TDP target (W) on battery (`battery_tdp_watts`), clamped to
  /// 5..30 W.
  final int batteryTdpWatts;
  static const defaultBatteryTdpWatts = 15;

  /// Transient refresh rate (Hz) on battery (`battery_refresh_rate`).
  final int batteryRefreshRate;
  static const defaultBatteryRefreshRate = 60;

  static int _powerSourceRefreshFrom(Object? value, int fallback) {
    if (value is! num || value <= 0) return fallback;
    return powerSourceRefreshChoices.reduce(
      (a, b) => (a - value).abs() <= (b - value).abs() ? a : b,
    );
  }

  /// Global default virtual gamepad target (`target_gamepad`: `xb360` | `ds5`).
  final GamepadTarget targetGamepad;

  /// Smart dock mode (`smart_dock_enabled`): blanks internal screen and routes
  /// audio to HDMI/DP when an external display is connected.
  final bool smartDockEnabled;

  /// When `true`, the quick menu opens with all expert controls expanded
  /// (`quick_menu_complete`). Defaults to `false` (Simple mode).
  final bool quickMenuComplete;

  factory Settings.fromMap(Map<String, dynamic> m) {
    Duration ms(String key, Duration fallback) {
      final v = m[key];
      return v is int ? Duration(milliseconds: v) : fallback;
    }

    final rawFallbacks = m['fallback_bindings'] as List?;
    final fallbacks = rawFallbacks != null
        ? List<String>.unmodifiable(rawFallbacks.map((e) => '$e'))
        : const <String>[];

    return Settings(
      background: m['background'] as String?,
      guideBinding: (m['guide_binding'] as String?) ?? 'GAMEPAD_BTN_MODE',
      fallbackBindings: fallbacks,
      accent: parseColor(m['accent'] as String?, const Color(0xFF00E5FF)),
      cornerRadiusFraction:
          (m['corner_radius_fraction'] as num?)?.toDouble() ?? 0.012,
      tileAspectRatio: (m['tile_aspect_ratio'] as num?)?.toDouble() ?? 1.0,
      launchTimeout: ms('launch_timeout_ms', const Duration(seconds: 8)),
      closeTimeout: ms('close_timeout_ms', const Duration(seconds: 5)),
      launcherWorkspace: (m['launcher_workspace'] as int?) ?? 1,
      appWorkspace: (m['app_workspace'] as int?) ?? 2,
      launcherAppId: (m['launcher_app_id'] as String?) ?? 'fl_launcher',
      userName: (m['user_name'] as String?) ?? 'Kiosk',
      avatar: switch (m['avatar']) {
        final String avatar when avatar.trim().isNotEmpty => avatar.trim(),
        _ => null,
      },
      showClock: (m['show_clock'] as bool?) ?? true,
      showNetwork: (m['show_network'] as bool?) ?? true,
      showBattery: (m['show_battery'] as bool?) ?? true,
      showDesktopButton: (m['show_desktop_button'] as bool?) ?? true,
      clockFormat: m['clock_format'] == '12h'
          ? ClockFormat.h12
          : ClockFormat.h24,
      showDate: (m['show_date'] as bool?) ?? false,
      showControllerBattery: (m['show_controller_battery'] as bool?) ?? true,
      overscanSafeAreaFraction:
          (m['overscan_safe_area_fraction'] as num?)?.toDouble() ?? 0.05,
      uiScale: ((m['ui_scale'] as num?)?.toDouble() ?? 1.0)
          .clamp(minUiScale, maxUiScale)
          .toDouble(),
      folderSources: Set<String>.unmodifiable(
        (m['folder_sources'] as List? ?? const []).map((value) => '$value'),
      ),
      hiddenEntryIds: Set<String>.unmodifiable(
        (m['hidden_entries'] as List? ?? const []).map((value) => '$value'),
      ),
      favoriteEntries: List<String>.unmodifiable(
        (m['favorite_entries'] as List? ?? const []).map((value) => '$value'),
      ),
      gameFolders: List<String>.unmodifiable(
        (m['game_folders'] as List? ?? const [])
            .map((value) => '$value'.trim())
            .where((folder) => folder.isNotEmpty)
            .toSet(),
      ),
      homeOrder:
          HomeOrder.values.asNameMap()[m['home_order']] ?? HomeOrder.recent,
      homeRowLimit: switch (m['home_row_limit']) {
        final int limit => limit.clamp(minHomeRowLimit, maxHomeRowLimit),
        _ => defaultHomeRowLimit,
      },
      homeFilters: (m['home_filters'] as bool?) ?? false,
      gridColumns: switch (m['grid_columns']) {
        final int columns => columns.clamp(minGridColumns, maxGridColumns),
        _ => defaultGridColumns,
      },
      exeRunner: switch (m['exe_runner']) {
        final String runner => runner.trim(),
        _ => '',
      },
      steamSource: (m['source_steam'] as bool?) ?? true,
      flatpakSource: (m['source_flatpak'] as bool?) ?? true,
      desktopSource: (m['source_desktop'] as bool?) ?? false,
      emulationSource: (m['source_emulation'] as bool?) ?? true,
      closeSteamAfterGame: (m['close_steam_after_game'] as bool?) ?? true,
      enhancements: Map<String, String>.unmodifiable({
        // Its name before the other enhancements came.
        if (m['fsr4_upgrade'] == true) 'fsr4': 'on',
        if (m['enhancements'] case final Map<dynamic, dynamic> stored)
          for (final MapEntry(:key, :value) in stored.entries)
            '$key': switch (value) {
              true => 'on',
              false => 'off',
              _ => '$value',
            },
      }),
      quickPins: switch (m['quick_pins']) {
        final List<dynamic> pins => List<String>.unmodifiable(
          pins.map((key) => '$key').toSet(),
        ),
        _ => defaultQuickPins,
      },
      language: const {'auto', 'fr', 'en'}.contains(m['language'])
          ? m['language'] as String
          : 'auto',
      animations: (m['animations'] as bool?) ?? true,
      soundEffects: (m['sound_effects'] as bool?) ?? true,
      soundVolume: ((m['sound_volume'] as num?)?.toDouble() ?? 0.7).clamp(
        0.0,
        1.0,
      ),
      soundDevice: switch (m['sound_device']) {
        final String device when device.trim().isNotEmpty => device.trim(),
        _ => 'default',
      },
      screenOffMinutes: _screenOffFrom(m['screen_off_minutes']),
      autoSleepMinutes: _autoSleepFrom(m['auto_sleep_minutes']),
      ledMode: LedMode.values.asNameMap()[m['led_mode']] ?? LedMode.accent,
      rumbleIntensity:
          RumbleIntensity.values.asNameMap()[m['rumble_intensity']] ??
          RumbleIntensity.high,
      lowBatteryWarningPercent: _lowBatteryWarningFrom(
        m['low_battery_warning_percent'],
      ),
      lowControllerBatteryWarningPercent: _lowBatteryWarningFrom(
        m['low_controller_battery_warning_percent'],
        fallback: defaultLowControllerBatteryWarningPercent,
      ),
      batteryEcoEnabled: (m['battery_eco_enabled'] as bool?) ?? false,
      batteryEcoThresholdPercent: _ecoThresholdFrom(
        m['battery_eco_threshold_percent'],
      ),
      batteryEcoTdpWatts: switch (m['battery_eco_tdp_watts']) {
        final num w => w.round().clamp(
          minBatteryEcoTdpWatts,
          maxBatteryEcoTdpWatts,
        ),
        _ => defaultBatteryEcoTdpWatts,
      },
      batteryEcoFpsLimit: _ecoFpsFrom(m['battery_eco_fps_limit']),
      acBatteryProfileEnabled:
          (m['ac_battery_profile_enabled'] as bool?) ?? true,
      acTdpWatts: switch (m['ac_tdp_watts']) {
        final num w => w.round().clamp(
          minPowerSourceTdpWatts,
          maxPowerSourceTdpWatts,
        ),
        _ => defaultAcTdpWatts,
      },
      acRefreshRate: _powerSourceRefreshFrom(
        m['ac_refresh_rate'],
        defaultAcRefreshRate,
      ),
      batteryTdpWatts: switch (m['battery_tdp_watts']) {
        final num w => w.round().clamp(
          minPowerSourceTdpWatts,
          maxPowerSourceTdpWatts,
        ),
        _ => defaultBatteryTdpWatts,
      },
      batteryRefreshRate: _powerSourceRefreshFrom(
        m['battery_refresh_rate'],
        defaultBatteryRefreshRate,
      ),
      targetGamepad:
          GamepadTarget.values.asNameMap()[m['target_gamepad']] ??
          GamepadTarget.xb360,
      smartDockEnabled: (m['smart_dock_enabled'] as bool?) ?? false,
      quickMenuComplete: (m['quick_menu_complete'] as bool?) ?? false,
    );
  }

  Settings copyWith({
    String? background,
    String? guideBinding,
    List<String>? fallbackBindings,
    Color? accent,
    double? cornerRadiusFraction,
    double? tileAspectRatio,
    Duration? launchTimeout,
    Duration? closeTimeout,
    int? launcherWorkspace,
    int? appWorkspace,
    String? launcherAppId,
    String? userName,
    String? avatar,

    /// Drops [avatar] (back to the name-derived colour) instead of keeping it.
    bool clearAvatar = false,
    bool? showClock,
    bool? showNetwork,
    bool? showBattery,
    bool? showDesktopButton,
    ClockFormat? clockFormat,
    bool? showDate,
    bool? showControllerBattery,
    double? overscanSafeAreaFraction,
    double? uiScale,
    Set<String>? folderSources,
    Set<String>? hiddenEntryIds,
    List<String>? favoriteEntries,
    List<String>? gameFolders,
    HomeOrder? homeOrder,
    int? homeRowLimit,
    bool? homeFilters,
    int? gridColumns,
    String? exeRunner,
    bool? steamSource,
    bool? flatpakSource,
    bool? desktopSource,
    bool? emulationSource,
    bool? closeSteamAfterGame,
    Map<String, String>? enhancements,
    List<String>? quickPins,
    String? language,
    bool? animations,
    bool? soundEffects,
    double? soundVolume,
    String? soundDevice,
    int? screenOffMinutes,
    int? autoSleepMinutes,
    LedMode? ledMode,
    RumbleIntensity? rumbleIntensity,
    int? lowBatteryWarningPercent,
    int? lowControllerBatteryWarningPercent,
    bool? batteryEcoEnabled,
    int? batteryEcoThresholdPercent,
    int? batteryEcoTdpWatts,
    int? batteryEcoFpsLimit,
    bool? acBatteryProfileEnabled,
    int? acTdpWatts,
    int? acRefreshRate,
    int? batteryTdpWatts,
    int? batteryRefreshRate,
    GamepadTarget? targetGamepad,
    bool? smartDockEnabled,
    bool? quickMenuComplete,
  }) {
    return Settings(
      background: background ?? this.background,
      guideBinding: guideBinding ?? this.guideBinding,
      fallbackBindings: fallbackBindings ?? this.fallbackBindings,
      accent: accent ?? this.accent,
      cornerRadiusFraction: cornerRadiusFraction ?? this.cornerRadiusFraction,
      tileAspectRatio: tileAspectRatio ?? this.tileAspectRatio,
      launchTimeout: launchTimeout ?? this.launchTimeout,
      closeTimeout: closeTimeout ?? this.closeTimeout,
      launcherWorkspace: launcherWorkspace ?? this.launcherWorkspace,
      appWorkspace: appWorkspace ?? this.appWorkspace,
      launcherAppId: launcherAppId ?? this.launcherAppId,
      userName: userName ?? this.userName,
      avatar: clearAvatar ? null : (avatar ?? this.avatar),
      showClock: showClock ?? this.showClock,
      showNetwork: showNetwork ?? this.showNetwork,
      showBattery: showBattery ?? this.showBattery,
      showDesktopButton: showDesktopButton ?? this.showDesktopButton,
      clockFormat: clockFormat ?? this.clockFormat,
      showDate: showDate ?? this.showDate,
      showControllerBattery:
          showControllerBattery ?? this.showControllerBattery,
      overscanSafeAreaFraction:
          overscanSafeAreaFraction ?? this.overscanSafeAreaFraction,
      uiScale: uiScale ?? this.uiScale,
      folderSources: folderSources ?? this.folderSources,
      hiddenEntryIds: hiddenEntryIds ?? this.hiddenEntryIds,
      favoriteEntries: favoriteEntries ?? this.favoriteEntries,
      gameFolders: gameFolders ?? this.gameFolders,
      homeOrder: homeOrder ?? this.homeOrder,
      homeRowLimit: homeRowLimit ?? this.homeRowLimit,
      homeFilters: homeFilters ?? this.homeFilters,
      gridColumns: gridColumns ?? this.gridColumns,
      exeRunner: exeRunner ?? this.exeRunner,
      steamSource: steamSource ?? this.steamSource,
      flatpakSource: flatpakSource ?? this.flatpakSource,
      desktopSource: desktopSource ?? this.desktopSource,
      emulationSource: emulationSource ?? this.emulationSource,
      closeSteamAfterGame: closeSteamAfterGame ?? this.closeSteamAfterGame,
      enhancements: enhancements ?? this.enhancements,
      quickPins: quickPins ?? this.quickPins,
      language: language ?? this.language,
      animations: animations ?? this.animations,
      soundEffects: soundEffects ?? this.soundEffects,
      soundVolume: soundVolume ?? this.soundVolume,
      soundDevice: soundDevice ?? this.soundDevice,
      screenOffMinutes: screenOffMinutes ?? this.screenOffMinutes,
      autoSleepMinutes: autoSleepMinutes ?? this.autoSleepMinutes,
      ledMode: ledMode ?? this.ledMode,
      rumbleIntensity: rumbleIntensity ?? this.rumbleIntensity,
      lowBatteryWarningPercent:
          lowBatteryWarningPercent ?? this.lowBatteryWarningPercent,
      lowControllerBatteryWarningPercent:
          lowControllerBatteryWarningPercent ??
          this.lowControllerBatteryWarningPercent,
      batteryEcoEnabled: batteryEcoEnabled ?? this.batteryEcoEnabled,
      batteryEcoThresholdPercent:
          batteryEcoThresholdPercent ?? this.batteryEcoThresholdPercent,
      batteryEcoTdpWatts: batteryEcoTdpWatts ?? this.batteryEcoTdpWatts,
      batteryEcoFpsLimit: batteryEcoFpsLimit ?? this.batteryEcoFpsLimit,
      acBatteryProfileEnabled:
          acBatteryProfileEnabled ?? this.acBatteryProfileEnabled,
      acTdpWatts: acTdpWatts ?? this.acTdpWatts,
      acRefreshRate: acRefreshRate ?? this.acRefreshRate,
      batteryTdpWatts: batteryTdpWatts ?? this.batteryTdpWatts,
      batteryRefreshRate: batteryRefreshRate ?? this.batteryRefreshRate,
      targetGamepad: targetGamepad ?? this.targetGamepad,
      smartDockEnabled: smartDockEnabled ?? this.smartDockEnabled,
      quickMenuComplete: quickMenuComplete ?? this.quickMenuComplete,
    );
  }

  /// [value] chosen for the enhancement option [key].
  Settings withEnhancement(String key, String value) =>
      copyWith(enhancements: {...enhancements, key: value});

  /// Three-way merge: a field [next] changed relative to [base] wins, any other
  /// keeps the [current] value (e.g. reloaded from disk meanwhile).
  /// `test/settings_merge_test.dart` fails when a field is missing here.
  static Settings merge(Settings base, Settings current, Settings next) {
    bool same(Object? a, Object? b) => switch ((a, b)) {
      (final List<dynamic> a, final List<dynamic> b) => listEquals(a, b),
      (final Set<dynamic> a, final Set<dynamic> b) => setEquals(a, b),
      (final Map<dynamic, dynamic> a, final Map<dynamic, dynamic> b) =>
        mapEquals(a, b),
      _ => a == b,
    };
    T pick<T>(T Function(Settings s) field) =>
        same(field(next), field(base)) ? field(current) : field(next);
    return current.copyWith(
      background: pick((s) => s.background),
      guideBinding: pick((s) => s.guideBinding),
      fallbackBindings: pick((s) => s.fallbackBindings),
      accent: pick((s) => s.accent),
      cornerRadiusFraction: pick((s) => s.cornerRadiusFraction),
      tileAspectRatio: pick((s) => s.tileAspectRatio),
      launchTimeout: pick((s) => s.launchTimeout),
      closeTimeout: pick((s) => s.closeTimeout),
      launcherWorkspace: pick((s) => s.launcherWorkspace),
      appWorkspace: pick((s) => s.appWorkspace),
      launcherAppId: pick((s) => s.launcherAppId),
      userName: pick((s) => s.userName),
      avatar: pick((s) => s.avatar),
      // A picture dropped in Settings must leave the configuration: copyWith
      // would otherwise keep the previous path.
      clearAvatar: next.avatar != base.avatar && next.avatar == null,
      showClock: pick((s) => s.showClock),
      showNetwork: pick((s) => s.showNetwork),
      showBattery: pick((s) => s.showBattery),
      showDesktopButton: pick((s) => s.showDesktopButton),
      clockFormat: pick((s) => s.clockFormat),
      showDate: pick((s) => s.showDate),
      showControllerBattery: pick((s) => s.showControllerBattery),
      overscanSafeAreaFraction: pick((s) => s.overscanSafeAreaFraction),
      uiScale: pick((s) => s.uiScale),
      folderSources: pick((s) => s.folderSources),
      hiddenEntryIds: pick((s) => s.hiddenEntryIds),
      favoriteEntries: pick((s) => s.favoriteEntries),
      gameFolders: pick((s) => s.gameFolders),
      homeOrder: pick((s) => s.homeOrder),
      homeRowLimit: pick((s) => s.homeRowLimit),
      homeFilters: pick((s) => s.homeFilters),
      gridColumns: pick((s) => s.gridColumns),
      exeRunner: pick((s) => s.exeRunner),
      steamSource: pick((s) => s.steamSource),
      flatpakSource: pick((s) => s.flatpakSource),
      desktopSource: pick((s) => s.desktopSource),
      emulationSource: pick((s) => s.emulationSource),
      closeSteamAfterGame: pick((s) => s.closeSteamAfterGame),
      enhancements: pick((s) => s.enhancements),
      quickPins: pick((s) => s.quickPins),
      language: pick((s) => s.language),
      animations: pick((s) => s.animations),
      soundEffects: pick((s) => s.soundEffects),
      soundVolume: pick((s) => s.soundVolume),
      soundDevice: pick((s) => s.soundDevice),
      screenOffMinutes: pick((s) => s.screenOffMinutes),
      autoSleepMinutes: pick((s) => s.autoSleepMinutes),
      ledMode: pick((s) => s.ledMode),
      rumbleIntensity: pick((s) => s.rumbleIntensity),
      lowBatteryWarningPercent: pick((s) => s.lowBatteryWarningPercent),
      lowControllerBatteryWarningPercent: pick(
        (s) => s.lowControllerBatteryWarningPercent,
      ),
      batteryEcoEnabled: pick((s) => s.batteryEcoEnabled),
      batteryEcoThresholdPercent: pick((s) => s.batteryEcoThresholdPercent),
      batteryEcoTdpWatts: pick((s) => s.batteryEcoTdpWatts),
      batteryEcoFpsLimit: pick((s) => s.batteryEcoFpsLimit),
      acBatteryProfileEnabled: pick((s) => s.acBatteryProfileEnabled),
      acTdpWatts: pick((s) => s.acTdpWatts),
      acRefreshRate: pick((s) => s.acRefreshRate),
      batteryTdpWatts: pick((s) => s.batteryTdpWatts),
      batteryRefreshRate: pick((s) => s.batteryRefreshRate),
      targetGamepad: pick((s) => s.targetGamepad),
      smartDockEnabled: pick((s) => s.smartDockEnabled),
      quickMenuComplete: pick((s) => s.quickMenuComplete),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (background != null) 'background': background,
      'guide_binding': guideBinding,
      'fallback_bindings': fallbackBindings,
      'accent': _colorToHex(accent),
      'corner_radius_fraction': cornerRadiusFraction,
      'tile_aspect_ratio': tileAspectRatio,
      'launch_timeout_ms': launchTimeout.inMilliseconds,
      'close_timeout_ms': closeTimeout.inMilliseconds,
      'launcher_workspace': launcherWorkspace,
      'app_workspace': appWorkspace,
      'launcher_app_id': launcherAppId,
      'user_name': userName,
      if (avatar != null) 'avatar': avatar,
      'show_clock': showClock,
      'show_network': showNetwork,
      'show_battery': showBattery,
      'show_desktop_button': showDesktopButton,
      'clock_format': switch (clockFormat) {
        ClockFormat.h24 => '24h',
        ClockFormat.h12 => '12h',
      },
      'show_date': showDate,
      'show_controller_battery': showControllerBattery,
      'overscan_safe_area_fraction': overscanSafeAreaFraction,
      'ui_scale': uiScale,
      'folder_sources': folderSources.toList(growable: false),
      'hidden_entries': hiddenEntryIds.toList(growable: false),
      'favorite_entries': favoriteEntries,
      'game_folders': gameFolders,
      'home_order': homeOrder.name,
      'home_row_limit': homeRowLimit,
      'home_filters': homeFilters,
      'grid_columns': gridColumns,
      'exe_runner': exeRunner,
      'source_steam': steamSource,
      'source_flatpak': flatpakSource,
      'source_desktop': desktopSource,
      'source_emulation': emulationSource,
      'close_steam_after_game': closeSteamAfterGame,
      'enhancements': enhancements,
      'quick_pins': quickPins,
      'language': language,
      'animations': animations,
      'sound_effects': soundEffects,
      'sound_volume': soundVolume,
      'sound_device': soundDevice,
      'screen_off_minutes': screenOffMinutes,
      'auto_sleep_minutes': autoSleepMinutes,
      'led_mode': ledMode.name,
      'rumble_intensity': rumbleIntensity.name,
      'low_battery_warning_percent': lowBatteryWarningPercent,
      'low_controller_battery_warning_percent':
          lowControllerBatteryWarningPercent,
      'battery_eco_enabled': batteryEcoEnabled,
      'battery_eco_threshold_percent': batteryEcoThresholdPercent,
      'battery_eco_tdp_watts': batteryEcoTdpWatts,
      'battery_eco_fps_limit': batteryEcoFpsLimit,
      'ac_battery_profile_enabled': acBatteryProfileEnabled,
      'ac_tdp_watts': acTdpWatts,
      'ac_refresh_rate': acRefreshRate,
      'battery_tdp_watts': batteryTdpWatts,
      'battery_refresh_rate': batteryRefreshRate,
      'target_gamepad': targetGamepad.name,
      'smart_dock_enabled': smartDockEnabled,
      'quick_menu_complete': quickMenuComplete,
    };
  }

  String _colorToHex(Color c) {
    String h(double v) => (v * 255).round().toRadixString(16).padLeft(2, '0');
    return '#${h(c.r)}${h(c.g)}${h(c.b)}'.toUpperCase();
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Settings &&
          runtimeType == other.runtimeType &&
          background == other.background &&
          guideBinding == other.guideBinding &&
          listEquals(fallbackBindings, other.fallbackBindings) &&
          accent == other.accent &&
          cornerRadiusFraction == other.cornerRadiusFraction &&
          tileAspectRatio == other.tileAspectRatio &&
          launchTimeout == other.launchTimeout &&
          closeTimeout == other.closeTimeout &&
          launcherWorkspace == other.launcherWorkspace &&
          appWorkspace == other.appWorkspace &&
          launcherAppId == other.launcherAppId &&
          userName == other.userName &&
          avatar == other.avatar &&
          showClock == other.showClock &&
          showNetwork == other.showNetwork &&
          showBattery == other.showBattery &&
          showDesktopButton == other.showDesktopButton &&
          clockFormat == other.clockFormat &&
          showDate == other.showDate &&
          showControllerBattery == other.showControllerBattery &&
          overscanSafeAreaFraction == other.overscanSafeAreaFraction &&
          uiScale == other.uiScale &&
          setEquals(folderSources, other.folderSources) &&
          setEquals(hiddenEntryIds, other.hiddenEntryIds) &&
          listEquals(favoriteEntries, other.favoriteEntries) &&
          listEquals(gameFolders, other.gameFolders) &&
          homeOrder == other.homeOrder &&
          homeRowLimit == other.homeRowLimit &&
          homeFilters == other.homeFilters &&
          gridColumns == other.gridColumns &&
          exeRunner == other.exeRunner &&
          steamSource == other.steamSource &&
          flatpakSource == other.flatpakSource &&
          desktopSource == other.desktopSource &&
          emulationSource == other.emulationSource &&
          closeSteamAfterGame == other.closeSteamAfterGame &&
          mapEquals(enhancements, other.enhancements) &&
          listEquals(quickPins, other.quickPins) &&
          language == other.language &&
          animations == other.animations &&
          soundEffects == other.soundEffects &&
          soundVolume == other.soundVolume &&
          soundDevice == other.soundDevice &&
          screenOffMinutes == other.screenOffMinutes &&
          autoSleepMinutes == other.autoSleepMinutes &&
          ledMode == other.ledMode &&
          rumbleIntensity == other.rumbleIntensity &&
          lowBatteryWarningPercent == other.lowBatteryWarningPercent &&
          lowControllerBatteryWarningPercent ==
              other.lowControllerBatteryWarningPercent &&
          batteryEcoEnabled == other.batteryEcoEnabled &&
          batteryEcoThresholdPercent == other.batteryEcoThresholdPercent &&
          batteryEcoTdpWatts == other.batteryEcoTdpWatts &&
          batteryEcoFpsLimit == other.batteryEcoFpsLimit &&
          acBatteryProfileEnabled == other.acBatteryProfileEnabled &&
          acTdpWatts == other.acTdpWatts &&
          acRefreshRate == other.acRefreshRate &&
          batteryTdpWatts == other.batteryTdpWatts &&
          batteryRefreshRate == other.batteryRefreshRate &&
          targetGamepad == other.targetGamepad &&
          smartDockEnabled == other.smartDockEnabled &&
          quickMenuComplete == other.quickMenuComplete;

  @override
  int get hashCode => Object.hashAll([
    background,
    guideBinding,
    Object.hashAll(fallbackBindings),
    accent,
    cornerRadiusFraction,
    tileAspectRatio,
    launchTimeout,
    closeTimeout,
    launcherWorkspace,
    appWorkspace,
    launcherAppId,
    userName,
    avatar,
    showClock,
    showNetwork,
    showBattery,
    showDesktopButton,
    clockFormat,
    showDate,
    showControllerBattery,
    overscanSafeAreaFraction,
    uiScale,
    Object.hashAllUnordered(folderSources),
    Object.hashAllUnordered(hiddenEntryIds),
    Object.hashAll(favoriteEntries),
    Object.hashAll(gameFolders),
    homeOrder,
    homeRowLimit,
    homeFilters,
    gridColumns,
    exeRunner,
    steamSource,
    flatpakSource,
    desktopSource,
    emulationSource,
    closeSteamAfterGame,
    Object.hashAllUnordered(
      enhancements.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    Object.hashAll(quickPins),
    language,
    animations,
    soundEffects,
    soundVolume,
    soundDevice,
    screenOffMinutes,
    autoSleepMinutes,
    ledMode,
    rumbleIntensity,
    lowBatteryWarningPercent,
    lowControllerBatteryWarningPercent,
    batteryEcoEnabled,
    batteryEcoThresholdPercent,
    batteryEcoTdpWatts,
    batteryEcoFpsLimit,
    acBatteryProfileEnabled,
    acTdpWatts,
    acRefreshRate,
    batteryTdpWatts,
    batteryRefreshRate,
    targetGamepad,
    smartDockEnabled,
    quickMenuComplete,
  ]);
}

/// The whole parsed configuration.
@immutable
class LauncherConfig {
  LauncherConfig({required this.settings, required List<MenuSection> sections})
    : sections = List.unmodifiable(sections),
      _indexById = {
        for (final s in sections)
          for (final e in s.entries) e.id: e,
      };

  LauncherConfig._share(LauncherConfig other, this.settings)
    : sections = other.sections,
      _indexById = other._indexById;

  final Settings settings;
  final List<MenuSection> sections;
  final Map<String, MenuEntry> _indexById;

  /// Same sections (the very same list, so a `select` on them sees no
  /// change), other [settings].
  LauncherConfig withSettings(Settings settings) =>
      LauncherConfig._share(this, settings);

  /// Flattened list of every entry across sections.
  List<MenuEntry> get allEntries => [for (final s in sections) ...s.entries];

  LauncherConfig withGuideBinding(String encoded) => LauncherConfig(
    settings: settings.copyWith(guideBinding: encoded),
    sections: sections,
  );

  /// Lookup instantané en O(1).
  MenuEntry? entryById(String id) => _indexById[id];

  factory LauncherConfig.fromMap(Map<String, dynamic> m) {
    final settings = Settings.fromMap(
      (m['settings'] as Map?)?.cast<String, dynamic>() ?? {},
    );
    final rawMenus = (m['menu'] as List?) ?? const [];
    final sections = rawMenus
        .map((e) => MenuSection.fromMap((e as Map).cast<String, dynamic>()))
        .toList();

    // Validation stricte d'unicité d'ID (§10).
    final seen = <String>{};
    for (final s in sections) {
      for (final e in s.entries) {
        if (!seen.add(e.id)) {
          throw FormatException(
            'Duplicate entry id detected in config: "${e.id}"',
          );
        }
      }
    }
    return LauncherConfig(settings: settings, sections: sections);
  }

  Map<String, dynamic> toMap() {
    return {
      'settings': settings.toMap(),
      'menu': sections.map((s) => s.toMap()).toList(growable: false),
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LauncherConfig &&
          runtimeType == other.runtimeType &&
          settings == other.settings &&
          listEquals(sections, other.sections);

  @override
  int get hashCode => Object.hash(settings, Object.hashAll(sections));
}
