// Layer 3 — global settings (§5.6, §10): the `[settings]` table.
//
// A setting that belongs to a group (`sound`, `home`…) lives in that group's
// file; the others are here. Either way it is declared with its default,
// parsed, copied and listed in `values` in its own class, and written once in
// [Settings.toMap].

import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/config/config_value.dart';
import 'package:switch_launcher/src/config/energy_settings.dart';
import 'package:switch_launcher/src/config/home_settings.dart';
import 'package:switch_launcher/src/config/session_settings.dart';
import 'package:switch_launcher/src/config/sound_settings.dart';
import 'package:switch_launcher/src/config/sources_settings.dart';
import 'package:switch_launcher/src/config/status_bar_settings.dart';
import 'package:switch_launcher/src/config/user_settings.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/domain/led_mode.dart';
import 'package:switch_launcher/src/domain/rumble_intensity.dart';
import 'package:switch_launcher/src/domain/update_channel.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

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

/// Global settings + theme hooks (§5.6, §10).
class Settings extends ConfigValue {
  const Settings({
    this.user = const UserSettings(),
    this.home = const HomeSettings(),
    this.statusBar = const StatusBarSettings(),
    this.sources = const SourcesSettings(),
    this.sound = const SoundSettings(),
    this.energy = const EnergySettings(),
    this.eco = const BatteryEcoSettings(),
    this.powerProfile = const PowerProfileSettings(),
    this.session = const SessionSettings(),
    this.guideBinding = 'GAMEPAD_BTN_MODE',
    List<String> fallbackBindings = const [],
    this.accent = const Color(0xFF38BDF8),
    this.uiScale = 1.0,
    this.animations = true,
    this.language = 'auto',
    Map<String, String> enhancements = const {},
    List<String> quickPins = defaultQuickPins,
    this.quickMenuComplete = false,
    this.trackPlayTime = true,
    this.ledMode = LedMode.off,
    this.rumbleIntensity = RumbleIntensity.high,
    this.targetGamepad = GamepadTarget.xb360,
    this.updateChannel = UpdateChannel.stable,
  }) : _fallbackBindings = fallbackBindings,
       _enhancements = enhancements,
       _quickPins = quickPins;

  final UserSettings user;
  final HomeSettings home;
  final StatusBarSettings statusBar;
  final SourcesSettings sources;
  final SoundSettings sound;
  final EnergySettings energy;
  final BatteryEcoSettings eco;
  final PowerProfileSettings powerProfile;
  final SessionSettings session;

  final String guideBinding;
  final List<String> _fallbackBindings;
  List<String> get fallbackBindings => List.unmodifiable(_fallbackBindings);
  final Color accent;

  /// Size of the whole interface on top of the screen-height scaling, from
  /// [minUiScale] to [maxUiScale] (1 = 100 %). Set in Settings › Appearance.
  final double uiScale;
  static const minUiScale = .75;
  static const maxUiScale = 1.5;

  /// Micro-animations of the interface; false also when the system asks to
  /// disable them.
  final bool animations;
  final String language;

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

  /// When `true`, the quick menu opens with all expert controls expanded
  /// (`quick_menu_complete`). Defaults to `false` (Simple mode).
  final bool quickMenuComplete;

  /// Counts the time spent in each application (`track_play_time`). What was
  /// counted is kept when it is turned off.
  final bool trackPlayTime;

  /// Joystick ring LED mode (`led_mode`: `off`, `accent`, `white`).
  final LedMode ledMode;

  /// Controller rumble intensity (`rumble_intensity`: `off`, `low`, `medium`,
  /// `high`).
  final RumbleIntensity rumbleIntensity;

  /// Global default virtual gamepad target (`target_gamepad`: `xb360` | `ds5`).
  final GamepadTarget targetGamepad;

  /// Releases the self-update offers (`update_channel`: `stable` | `beta`).
  final UpdateChannel updateChannel;

  static UpdateChannel _parseChannel(Object? raw) {
    if (raw == null) return UpdateChannel.stable;
    final channel = UpdateChannel.values.asNameMap()[raw];
    if (channel == null) {
      Log.app.warning('config: unknown update_channel "$raw", using stable');
    }
    return channel ?? UpdateChannel.stable;
  }

  factory Settings.fromMap(Map<String, dynamic> m) {
    final rawFallbacks = m['fallback_bindings'] as List?;
    final fallbacks = rawFallbacks != null
        ? List<String>.unmodifiable(rawFallbacks.map((e) => '$e'))
        : const <String>[];

    return Settings(
      user: UserSettings.fromMap(m),
      home: HomeSettings.fromMap(m),
      statusBar: StatusBarSettings.fromMap(m),
      sources: SourcesSettings.fromMap(m),
      sound: SoundSettings.fromMap(m),
      energy: EnergySettings.fromMap(m),
      eco: BatteryEcoSettings.fromMap(m),
      powerProfile: PowerProfileSettings.fromMap(m),
      session: SessionSettings.fromMap(m),
      guideBinding: (m['guide_binding'] as String?) ?? 'GAMEPAD_BTN_MODE',
      fallbackBindings: fallbacks,
      accent: parseColor(m['accent'] as String?, const Color(0xFF38BDF8)),
      uiScale: clampFinite(m['ui_scale'] as num?, 1.0, minUiScale, maxUiScale),
      animations: (m['animations'] as bool?) ?? true,
      language: const {'auto', 'fr', 'en'}.contains(m['language'])
          ? m['language'] as String
          : 'auto',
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
      quickMenuComplete: (m['quick_menu_complete'] as bool?) ?? false,
      trackPlayTime: switch (m['track_play_time']) {
        final bool v => v,
        _ => true,
      },
      ledMode: LedMode.values.asNameMap()[m['led_mode']] ?? LedMode.off,
      rumbleIntensity:
          RumbleIntensity.values.asNameMap()[m['rumble_intensity']] ??
          RumbleIntensity.high,
      targetGamepad:
          GamepadTarget.values.asNameMap()[m['target_gamepad']] ??
          GamepadTarget.xb360,
      updateChannel: _parseChannel(m['update_channel']),
    );
  }

  Settings copyWith({
    UserSettings? user,
    HomeSettings? home,
    StatusBarSettings? statusBar,
    SourcesSettings? sources,
    SoundSettings? sound,
    EnergySettings? energy,
    BatteryEcoSettings? eco,
    PowerProfileSettings? powerProfile,
    SessionSettings? session,
    String? guideBinding,
    List<String>? fallbackBindings,
    Color? accent,
    double? uiScale,
    bool? animations,
    String? language,
    Map<String, String>? enhancements,
    List<String>? quickPins,
    bool? quickMenuComplete,
    bool? trackPlayTime,
    LedMode? ledMode,
    RumbleIntensity? rumbleIntensity,
    GamepadTarget? targetGamepad,
    UpdateChannel? updateChannel,
  }) => Settings(
    user: user ?? this.user,
    home: home ?? this.home,
    statusBar: statusBar ?? this.statusBar,
    sources: sources ?? this.sources,
    sound: sound ?? this.sound,
    energy: energy ?? this.energy,
    eco: eco ?? this.eco,
    powerProfile: powerProfile ?? this.powerProfile,
    session: session ?? this.session,
    guideBinding: guideBinding ?? this.guideBinding,
    fallbackBindings: fallbackBindings ?? this.fallbackBindings,
    accent: accent ?? this.accent,
    uiScale: uiScale ?? this.uiScale,
    animations: animations ?? this.animations,
    language: language ?? this.language,
    enhancements: enhancements ?? this.enhancements,
    quickPins: quickPins ?? this.quickPins,
    quickMenuComplete: quickMenuComplete ?? this.quickMenuComplete,
    trackPlayTime: trackPlayTime ?? this.trackPlayTime,
    ledMode: ledMode ?? this.ledMode,
    rumbleIntensity: rumbleIntensity ?? this.rumbleIntensity,
    targetGamepad: targetGamepad ?? this.targetGamepad,
    updateChannel: updateChannel ?? this.updateChannel,
  );

  /// Three-way merge: a key of the file that [next] changed relative to [base]
  /// wins (or goes, when [next] no longer writes it), any other keeps its
  /// [current] value (e.g. reloaded from disk meanwhile). Done on [toMap], so
  /// it is per setting, never per group, and has no field list of its own:
  /// `fromMap(toMap(x)) == x` is what `test/settings_merge_test.dart` checks.
  static Settings merge(Settings base, Settings current, Settings next) {
    final before = base.toMap();
    final after = next.toMap();
    final merged = current.toMap();
    for (final key in {...before.keys, ...after.keys}) {
      if (_sameEntry(key, before[key], after[key])) continue;
      if (after.containsKey(key)) {
        merged[key] = after[key];
      } else {
        merged.remove(key);
      }
    }
    return Settings.fromMap(merged);
  }

  /// Keys written as lists whose order means nothing.
  static const _unorderedKeys = {'folder_sources', 'hidden_entries'};

  static bool _sameEntry(String key, Object? a, Object? b) => switch ((a, b)) {
    (final List<Object?> a, final List<Object?> b) =>
      _unorderedKeys.contains(key)
          ? setEquals(a.toSet(), b.toSet())
          : listEquals(a, b),
    (final Map<Object?, Object?> a, final Map<Object?, Object?> b) => mapEquals(
      a,
      b,
    ),
    _ => a == b,
  };

  /// The `[settings]` table, in the order the file is written.
  Map<String, dynamic> toMap() {
    return {
      if (home.background != null) 'background': home.background,
      'guide_binding': guideBinding,
      'fallback_bindings': fallbackBindings,
      'accent': _colorToHex(accent),
      'corner_radius_fraction': home.cornerRadiusFraction,
      'tile_aspect_ratio': home.tileAspectRatio,
      'launch_timeout_ms': session.launchTimeout.inMilliseconds,
      'close_timeout_ms': session.closeTimeout.inMilliseconds,
      'launcher_workspace': session.launcherWorkspace,
      'app_workspace': session.appWorkspace,
      'launcher_app_id': session.launcherAppId,
      'user_name': user.name,
      if (user.avatar != null) 'avatar': user.avatar,
      'show_clock': statusBar.showClock,
      'show_network': statusBar.showNetwork,
      'show_battery': statusBar.showBattery,
      'show_desktop_button': home.showDesktopButton,
      'clock_format': switch (statusBar.clockFormat) {
        ClockFormat.h24 => '24h',
        ClockFormat.h12 => '12h',
      },
      'show_date': statusBar.showDate,
      'show_controller_battery': statusBar.showControllerBattery,
      'ui_scale': uiScale,
      'folder_sources': home.folderSources.toList(growable: false),
      'hidden_entries': home.hiddenEntryIds.toList(growable: false),
      'favorite_entries': home.favoriteEntries,
      'game_folders': sources.gameFolders,
      'home_order': home.order.name,
      'home_row_limit': home.rowLimit,
      'home_filters': home.filters,
      'grid_columns': home.gridColumns,
      'exe_runner': sources.exeRunner,
      'source_steam': sources.steam,
      'source_flatpak': sources.flatpak,
      'source_desktop': sources.desktop,
      'source_emulation': sources.emulation,
      'close_steam_after_game': sources.closeSteamAfterGame,
      if (sources.steamGridDbApiKey.isNotEmpty)
        'steamgriddb_api_key': sources.steamGridDbApiKey,
      if (sources.customArtworks.isNotEmpty)
        'custom_artworks': sources.customArtworks,
      'quick_pins': quickPins,
      'language': language,
      'animations': animations,
      'sound_effects': sound.effects,
      'sound_volume': sound.volume,
      'sound_device': sound.device,
      'screen_off_minutes': energy.screenOffMinutes,
      'auto_sleep_minutes': energy.autoSleepMinutes,
      'led_mode': ledMode.name,
      'rumble_intensity': rumbleIntensity.name,
      'low_battery_warning_percent': energy.lowBatteryWarningPercent,
      'low_controller_battery_warning_percent':
          energy.lowControllerBatteryWarningPercent,
      'battery_eco_enabled': eco.enabled,
      'battery_eco_threshold_percent': eco.thresholdPercent,
      'battery_eco_tdp_watts': eco.tdpWatts,
      'battery_eco_fps_limit': eco.fpsLimit,
      'battery_eco_brightness_percent': eco.brightnessPercent,
      'panel_saving_level': energy.panelSavingLevel,
      'ac_battery_profile_enabled': powerProfile.enabled,
      'ac_tdp_watts': powerProfile.acTdpWatts,
      'ac_refresh_rate': powerProfile.acRefreshRate,
      'battery_tdp_watts': powerProfile.batteryTdpWatts,
      'battery_refresh_rate': powerProfile.batteryRefreshRate,
      'target_gamepad': targetGamepad.name,
      'smart_dock_enabled': energy.smartDock,
      'quick_menu_complete': quickMenuComplete,
      // Written only when chosen.
      if (home.wallpaperDim > 0) 'wallpaper_dim': home.wallpaperDim,
      if (home.wallpaperBlur > 0) 'wallpaper_blur': home.wallpaperBlur,
      if (!trackPlayTime) 'track_play_time': false,
      if (updateChannel != UpdateChannel.stable)
        'update_channel': updateChannel.name,
    };
  }

  String _colorToHex(Color c) {
    String h(double v) => (v * 255).round().toRadixString(16).padLeft(2, '0');
    return '#${h(c.r)}${h(c.g)}${h(c.b)}'.toUpperCase();
  }

  @override
  List<Object?> get values => [
    user,
    home,
    statusBar,
    sources,
    sound,
    energy,
    eco,
    powerProfile,
    session,
    guideBinding,
    _fallbackBindings,
    accent,
    uiScale,
    animations,
    language,
    _enhancements,
    _quickPins,
    quickMenuComplete,
    trackPlayTime,
    ledMode,
    rumbleIntensity,
    targetGamepad,
    updateChannel,
  ];
}
