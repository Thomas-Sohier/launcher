import 'package:flutter/material.dart';
import 'package:launcher_moonlight/launcher_moonlight.dart';
import 'package:switch_launcher/src/app/app_version.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';

import 'settings_row_action.dart';
import 'settings_view.dart';

typedef RowValue =
    String Function(SettingsView v, Settings s, AppStrings strings);

class RowDef {
  const RowDef(
    this.label, {
    this.value,
    this.action,
    this.stepper,
    this.isSectionHeading = false,
  });
  final String label;
  final RowValue? value;
  final SettingsRowAction? action;

  /// A numeric setting: A holds the focus on the row, the arrows change the
  /// value, A saves it and B puts it back.
  final RowStepper? stepper;
  final bool isSectionHeading;

  /// Informational rows and section headings are skipped by controller focus.
  bool get isSelectable =>
      (action != null || stepper != null) && !isSectionHeading;
}

/// A whole number set from the controller, between [min] and [max]: ←/→
/// move it by [step], L/R by [largeStep].
class RowStepper {
  const RowStepper({
    required this.min,
    required this.max,
    required this.read,
    required this.write,
    this.step = 1,
    this.largeStep = 10,
    this.format = _plain,
  });
  final int min;
  final int max;
  final int step;
  final int largeStep;
  final int Function(Settings settings) read;
  final Settings Function(Settings settings, int value) write;

  /// How the value reads on the row and in the confirmation toast.
  final String Function(int value) format;

  static String _plain(int value) => '$value';

  /// [value] moved by [direction] steps (large ones when [large]), kept
  /// within [min]..[max].
  int move(int value, int direction, {bool large = false}) =>
      (value + direction * (large ? largeStep : step)).clamp(min, max);
}

/// Interface size row, in percent of the screen-height scaling.
String uiScaleLabel(int percent) => '$percent %';

class CatDef {
  const CatDef(this.title, this.icon, this.rows);
  final String title;
  final IconData icon;
  final List<RowDef> rows;

  List<int> get selectableRowIndexes => [
    for (var i = 0; i < rows.length; i++)
      if (rows[i].isSelectable) i,
  ];
}

const settingsAccentChoices = <({String label, Color color})>[
  (label: 'Cyan', color: Color(0xFF00E5FF)),
  (label: 'Blue', color: Color(0xFF448AFF)),
  (label: 'Purple', color: Color(0xFFB06CFF)),
  (label: 'Green', color: Color(0xFF35D49A)),
  (label: 'Orange', color: Color(0xFFFF7849)),
  (label: 'Red', color: Color(0xFFFF4D67)),
];

const settingsTileRatioChoices = <({String label, double ratio})>[
  (label: '16:9', ratio: 16 / 9),
  (label: '3:2', ratio: 3 / 2),
  (label: '4:3', ratio: 4 / 3),
  (label: 'Square', ratio: 1),
];

String accentChoiceLabel(Color color, AppStrings strings) =>
    settingsAccentChoices
        .where((choice) => choice.color == color)
        .map((choice) => strings.text(choice.label))
        .firstOrNull ??
    strings.text('Custom');

String tileRatioChoiceLabel(double ratio, AppStrings strings) =>
    settingsTileRatioChoices
        .where((choice) => (choice.ratio - ratio).abs() < .01)
        .map((choice) => strings.text(choice.label))
        .firstOrNull ??
    strings.text('Custom');

({String label, Color color}) nextAccentChoice(Color currentColor) {
  final current = settingsAccentChoices.indexWhere(
    (choice) => choice.color == currentColor,
  );
  return settingsAccentChoices[(current + 1) % settingsAccentChoices.length];
}

({String label, double ratio}) nextTileRatioChoice(double currentRatio) {
  final current = settingsTileRatioChoices.indexWhere(
    (choice) => (choice.ratio - currentRatio).abs() < .01,
  );
  return settingsTileRatioChoices[(current + 1) %
      settingsTileRatioChoices.length];
}

/// Volume steps offered by Settings; `sound_volume` may hold any value.
const settingsVolumeChoices = <double>[.2, .4, .6, .8, 1];

String volumeLabel(double volume) => '${(volume * 100).round()} %';

/// The next step above [current], wrapping to the quietest one.
double nextVolumeChoice(double current) => settingsVolumeChoices.firstWhere(
  (choice) => choice > current + .01,
  orElse: () => settingsVolumeChoices.first,
);

String folderSourcesLabel(Set<String> sources, AppStrings strings) {
  final local = sources.contains('local');
  final moonlight = sources.contains('moonlight');
  if (local && moonlight) return strings.text('Both');
  if (local) return strings.text('Local PC');
  if (moonlight) return 'Moonlight';
  return strings.text('None');
}

String homeOrderLabel(HomeOrder order, AppStrings strings) =>
    strings.text(switch (order) {
      HomeOrder.recent => 'Last launched',
      HomeOrder.config => 'Configuration',
    });

/// Clock row: 24-hour, then 12-hour, then hidden.
String clockLabel(Settings s, AppStrings strings) => strings.text(
  !s.showClock
      ? 'Hidden'
      : switch (s.clockFormat) {
          ClockFormat.h24 => '24-hour',
          ClockFormat.h12 => '12-hour',
        },
);

Settings nextClockChoice(Settings s) => !s.showClock
    ? s.copyWith(showClock: true, clockFormat: ClockFormat.h24)
    : s.clockFormat == ClockFormat.h24
    ? s.copyWith(clockFormat: ClockFormat.h12)
    : s.copyWith(showClock: false);

String _onOff(bool? value, AppStrings strings) =>
    strings.text(value == true ? 'On' : 'Off');
String _surround(MoonlightSurround? value) => switch (value) {
  MoonlightSurround.fiveOne => '5.1',
  MoonlightSurround.sevenOne => '7.1',
  _ => 'Off',
};

final List<CatDef> kSettingsSchema = [
  CatDef('Controllers', Icons.sports_esports, [
    RowDef(
      'Guide button',
      value: (v, s, strings) => v.guideBinding.describe(),
      action: SettingsRowAction.reassignGuide,
    ),
    RowDef(
      'Connected controllers',
      value: (v, s, strings) => strings.connectedControllers(v.gamepadCount),
    ),
  ]),
  CatDef('Appearance', Icons.palette_outlined, [
    RowDef(
      'Language',
      value: (v, s, strings) => switch (s.language) {
        'fr' => strings.text('French'),
        'en' => strings.text('English'),
        _ => strings.text('Automatic'),
      },
      action: SettingsRowAction.cycleLanguage,
    ),
    RowDef(
      'Accent colour',
      value: (v, s, strings) => accentChoiceLabel(s.accent, strings),
      action: SettingsRowAction.cycleAccent,
    ),
    RowDef(
      'Interface size',
      value: (v, s, strings) => uiScaleLabel((s.uiScale * 100).round()),
      stepper: RowStepper(
        min: (Settings.minUiScale * 100).round(),
        max: (Settings.maxUiScale * 100).round(),
        step: 5,
        largeStep: 25,
        format: uiScaleLabel,
        read: (s) => (s.uiScale * 100).round(),
        write: (s, percent) => s.copyWith(uiScale: percent / 100),
      ),
    ),
    RowDef(
      'Sound effects',
      value: (v, s, strings) => _onOff(s.soundEffects, strings),
      action: SettingsRowAction.toggleSoundEffects,
    ),
    RowDef(
      'Volume',
      value: (v, s, strings) => volumeLabel(s.soundVolume),
      action: SettingsRowAction.cycleSoundVolume,
    ),
    RowDef(
      'Tile shape',
      value: (v, s, strings) =>
          tileRatioChoiceLabel(s.tileAspectRatio, strings),
      action: SettingsRowAction.cycleTileRatio,
    ),
    const RowDef('Home screen', isSectionHeading: true),
    RowDef(
      'Folder organisation',
      value: (v, s, strings) => folderSourcesLabel(s.folderSources, strings),
      action: SettingsRowAction.cycleFolderSources,
    ),
    RowDef(
      'Tile order',
      value: (v, s, strings) => homeOrderLabel(s.homeOrder, strings),
      action: SettingsRowAction.toggleHomeOrder,
    ),
    RowDef(
      'Tiles per row',
      value: (v, s, strings) => '${s.homeRowLimit}',
      stepper: RowStepper(
        min: Settings.minHomeRowLimit,
        max: Settings.maxHomeRowLimit,
        read: (s) => s.homeRowLimit,
        write: (s, limit) => s.copyWith(homeRowLimit: limit),
      ),
    ),
    const RowDef('Status bar', isSectionHeading: true),
    RowDef(
      'Clock',
      value: (v, s, strings) => clockLabel(s, strings),
      action: SettingsRowAction.cycleClock,
    ),
    RowDef(
      'Date',
      value: (v, s, strings) => _onOff(s.showDate, strings),
      action: SettingsRowAction.toggleDate,
    ),
    RowDef(
      'Network',
      value: (v, s, strings) => _onOff(s.showNetwork, strings),
      action: SettingsRowAction.toggleNetwork,
    ),
    RowDef(
      'Controller battery',
      value: (v, s, strings) => _onOff(s.showControllerBattery, strings),
      action: SettingsRowAction.toggleControllerBattery,
    ),
  ]),
  CatDef('Moonlight', Icons.cast_connected, [
    RowDef(
      'Discover Sunshine host',
      value: (v, s, strings) => strings.text('Scan network'),
      action: SettingsRowAction.discoverMoonlightHost,
    ),
    RowDef(
      'Host',
      value: (v, s, strings) => v.moonlightHost,
      action: SettingsRowAction.cycleMoonlightHost,
    ),
    RowDef(
      'Pair with host',
      value: (v, s, strings) => strings.text('Show PIN'),
      action: SettingsRowAction.pairMoonlightHost,
    ),
    RowDef(
      'Application',
      value: (v, s, strings) => v.moonlightApplication,
      action: SettingsRowAction.cycleMoonlightApplication,
    ),
    RowDef(
      'Refresh applications',
      value: (v, s, strings) => strings.text('Refresh now'),
      action: SettingsRowAction.refreshMoonlightCatalog,
    ),
    RowDef(
      'Stream quality',
      value: (v, s, strings) => v.moonlightProfile,
      action: SettingsRowAction.cycleMoonlightProfile,
    ),
    RowDef(
      'Codec',
      value: (v, s, strings) =>
          v.streamProfile?.codec.name.toUpperCase() ?? 'Auto',
      action: SettingsRowAction.cycleMoonlightCodec,
    ),
    RowDef(
      'HDR',
      value: (v, s, strings) => _onOff(v.streamProfile?.hdr, strings),
      action: SettingsRowAction.toggleMoonlightHdr,
    ),
    RowDef(
      'Rotation',
      value: (v, s, strings) => '${v.streamProfile?.rotation ?? 0}°',
      action: SettingsRowAction.cycleMoonlightRotation,
    ),
    RowDef(
      'WAN optimisation',
      value: (v, s, strings) => v.streamProfile?.remote.name ?? 'auto',
      action: SettingsRowAction.cycleMoonlightRemote,
    ),
    RowDef(
      'Host local audio',
      value: (v, s, strings) => _onOff(v.streamProfile?.localAudio, strings),
      action: SettingsRowAction.toggleMoonlightLocalAudio,
    ),
    RowDef(
      'Surround',
      value: (v, s, strings) => _surround(v.streamProfile?.surround),
      action: SettingsRowAction.cycleMoonlightSurround,
    ),
    RowDef(
      'Allow game settings',
      value: (v, s, strings) =>
          _onOff(v.streamProfile?.allowGameSettings, strings),
      action: SettingsRowAction.toggleMoonlightGameSettings,
    ),
    RowDef(
      'Allow unsupported modes',
      value: (v, s, strings) =>
          _onOff(v.streamProfile?.allowUnsupported, strings),
      action: SettingsRowAction.toggleMoonlightUnsupported,
    ),
    RowDef(
      'Quit remote app after stream',
      value: (v, s, strings) => _onOff(v.streamProfile?.quitAppAfter, strings),
      action: SettingsRowAction.toggleMoonlightQuitAfter,
    ),
    RowDef(
      'View only',
      value: (v, s, strings) => _onOff(v.streamProfile?.viewOnly, strings),
      action: SettingsRowAction.toggleMoonlightViewOnly,
    ),
    RowDef(
      'Gamepad mouse emulation',
      value: (v, s, strings) =>
          _onOff(v.streamProfile?.mouseEmulation, strings),
      action: SettingsRowAction.toggleMoonlightMouseEmulation,
    ),
    RowDef(
      'Windowed',
      value: (v, s, strings) => _onOff(v.streamProfile?.windowed, strings),
      action: SettingsRowAction.toggleMoonlightWindowed,
    ),
    RowDef(
      'Platform',
      value: (v, s, strings) => v.streamProfile?.platform.name ?? 'auto',
      action: SettingsRowAction.cycleMoonlightPlatform,
    ),
    RowDef(
      'Logs',
      value: (v, s, strings) => v.streamProfile?.logLevel.name ?? 'normal',
      action: SettingsRowAction.cycleMoonlightLogLevel,
    ),
  ]),
  CatDef('Games', Icons.videogame_asset_outlined, [
    RowDef(
      'Game folders',
      value: (v, s, strings) => strings.folderCount(s.gameFolders.length),
      action: SettingsRowAction.manageGameFolders,
    ),
    RowDef('Detected games', value: (v, s, strings) => v.detectedGames),
    RowDef(
      'Scan folders again',
      value: (v, s, strings) => strings.text('Scan now'),
      action: SettingsRowAction.rescanGameFolders,
    ),
    RowDef(
      'Windows games (.exe)',
      value: (v, s, strings) => strings.text(v.windowsGames),
    ),
  ]),
  CatDef('About', Icons.info_outline, [
    RowDef('Version', value: (v, s, strings) => kAppVersion),
  ]),
];
