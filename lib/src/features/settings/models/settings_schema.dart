import 'package:flutter/material.dart';
import 'package:switch_launcher/src/app/app_version.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/models/library_filter.dart';
import 'package:switch_launcher/src/features/profile/models/profile_avatar.dart';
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
    this.cycles = false,
    this.swatch,
    this.toggle,
    this.level,
    this.preview,
    this.isSectionHeading = false,
  });
  final String label;
  final RowValue? value;
  final SettingsRowAction? action;

  /// A numeric setting: A holds the focus on the row, the arrows change the
  /// value, A saves it and B puts it back.
  final RowStepper? stepper;
  final bool isSectionHeading;

  /// The action walks through a list: the focused row frames its value with
  /// chevrons so the value reads as scrollable.
  final bool cycles;

  /// Colour shown before the value (accent row).
  final Color Function(Settings settings)? swatch;

  /// On/off setting drawn as a switch instead of the value text.
  final bool Function(SettingsView view, Settings settings)? toggle;

  /// 0..1 drawn as a level bar before the value (volume).
  final double Function(Settings settings)? level;

  /// Aspect ratio of the miniature tile drawn before the value (tile shape).
  final double? Function(Settings settings)? preview;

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
  const CatDef(this.title, this.icon, this.rows, {this.browsable = false});
  final String title;
  final IconData icon;
  final List<RowDef> rows;

  /// Read-only category: every row (but headings) takes the focus even
  /// without an action, so the controller can scroll a page longer than the
  /// screen. A on such a row only plays the boundary sound.
  final bool browsable;

  List<int> get selectableRowIndexes => [
    for (var i = 0; i < rows.length; i++)
      if (rows[i].isSelectable || (browsable && !rows[i].isSectionHeading)) i,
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
  final grouped = CatalogOrganizer.grouped(sources);
  if (grouped.isEmpty) return strings.text('None');
  if (grouped.length == LibraryFilter.folders.length) {
    return strings.text('All sources');
  }
  return grouped.map((category) => strings.text(category.label)).join(', ');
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

final List<CatDef> kSettingsSchema = [
  CatDef('Profile', Icons.account_circle_outlined, [
    RowDef('Name', value: (v, s, strings) => s.userName),
    RowDef(
      'Picture',
      value: (v, s, strings) =>
          profileAvatarLabel(parseProfileAvatar(s.avatar), strings),
      action: SettingsRowAction.cycleAvatar,
    ),
    RowDef(
      'Choose a picture…',
      value: (v, s, strings) => strings.text('Browse'),
      action: SettingsRowAction.pickAvatarPicture,
    ),
  ]),
  CatDef('Controllers', Icons.sports_esports, [
    RowDef(
      'Guide button',
      value: (v, s, strings) => v.guideBinding.describe(),
      action: SettingsRowAction.reassignGuide,
    ),
    RowDef(
      'Connected controllers',
      value: (v, s, strings) => strings.connectedControllers(v.gamepadCount),
      action: SettingsRowAction.openControllers,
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
      cycles: true,
    ),
    RowDef(
      'Accent colour',
      value: (v, s, strings) => accentChoiceLabel(s.accent, strings),
      action: SettingsRowAction.cycleAccent,
      cycles: true,
      swatch: (s) => s.accent,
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
      action: SettingsRowAction.toggleSoundEffects,
      toggle: (v, s) => s.soundEffects,
    ),
    RowDef(
      'Volume',
      value: (v, s, strings) => volumeLabel(s.soundVolume),
      action: SettingsRowAction.cycleSoundVolume,
      cycles: true,
      level: (s) => s.soundVolume,
    ),
    RowDef(
      'Tile shape',
      value: (v, s, strings) =>
          tileRatioChoiceLabel(s.tileAspectRatio, strings),
      action: SettingsRowAction.cycleTileRatio,
      cycles: true,
      preview: (s) => s.tileAspectRatio,
    ),
    const RowDef('Home screen', isSectionHeading: true),
    RowDef(
      'Folder organisation',
      value: (v, s, strings) => folderSourcesLabel(s.folderSources, strings),
      action: SettingsRowAction.cycleFolderSources,
      cycles: true,
    ),
    RowDef(
      'Tile order',
      value: (v, s, strings) => homeOrderLabel(s.homeOrder, strings),
      action: SettingsRowAction.toggleHomeOrder,
      cycles: true,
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
      cycles: true,
    ),
    RowDef(
      'Date',
      action: SettingsRowAction.toggleDate,
      toggle: (v, s) => s.showDate,
    ),
    RowDef(
      'Network',
      action: SettingsRowAction.toggleNetwork,
      toggle: (v, s) => s.showNetwork,
    ),
    RowDef(
      'Battery',
      action: SettingsRowAction.toggleBattery,
      toggle: (v, s) => s.showBattery,
    ),
    RowDef(
      'Controller battery',
      action: SettingsRowAction.toggleControllerBattery,
      toggle: (v, s) => s.showControllerBattery,
    ),
    const RowDef('Dock', isSectionHeading: true),
    RowDef(
      'Desktop button',
      action: SettingsRowAction.toggleDesktopButton,
      toggle: (v, s) => s.showDesktopButton,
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
    RowDef(
      'FSR 4 in Windows games',
      action: SettingsRowAction.toggleFsr4Upgrade,
      toggle: (v, s) => s.fsr4Upgrade,
    ),
    const RowDef('Installed applications', isSectionHeading: true),
    RowDef(
      'Steam games',
      action: SettingsRowAction.toggleSteamSource,
      toggle: (v, s) => s.steamSource,
    ),
    RowDef(
      'Close Steam after the game',
      action: SettingsRowAction.toggleCloseSteam,
      toggle: (v, s) => s.closeSteamAfterGame,
    ),
    RowDef(
      'Flatpak applications',
      action: SettingsRowAction.toggleFlatpakSource,
      toggle: (v, s) => s.flatpakSource,
    ),
    RowDef(
      'Desktop entries',
      action: SettingsRowAction.toggleDesktopSource,
      toggle: (v, s) => s.desktopSource,
    ),
    RowDef(
      'Emulation',
      action: SettingsRowAction.toggleEmulationSource,
      toggle: (v, s) => s.emulationSource,
    ),
    RowDef(
      'Refresh applications',
      value: (v, s, strings) => strings.text('Refresh now'),
      action: SettingsRowAction.refreshAppSources,
    ),
  ]),
  CatDef('Applications', Icons.apps, [
    RowDef(
      'Added applications',
      value: (v, s, strings) => strings.applicationCount(v.applications.length),
      action: SettingsRowAction.manageApplications,
    ),
  ]),
  CatDef('About', Icons.info_outline, browsable: true, [
    RowDef('Version', value: (v, s, strings) => kAppVersion),
    RowDef(
      'Machine',
      value: (v, s, strings) => _orUnknown(v.system.machine, strings),
    ),
    RowDef(
      'Operating system',
      value: (v, s, strings) => _orUnknown(v.system.operatingSystem, strings),
    ),
    RowDef(
      'Kernel',
      value: (v, s, strings) => _orUnknown(v.system.kernel, strings),
    ),
    RowDef(
      'Uptime',
      value: (v, s, strings) => switch (v.system.uptime) {
        final up? => strings.uptime(up),
        null => strings.text('Unknown'),
      },
    ),
    RowDef(
      'Disk',
      value: (v, s, strings) =>
          switch ((v.system.diskFreeBytes, v.system.diskTotalBytes)) {
            (final free?, final total?) => strings.diskFree(free, total),
            _ => strings.text('Unknown'),
          },
    ),
    RowDef(
      'Display',
      value: (v, s, strings) => switch (v.screenSize) {
        final size? => strings.resolution(size),
        null => strings.text('Unknown'),
      },
    ),
    RowDef(
      'IP address',
      value: (v, s, strings) => _orUnknown(v.address, strings),
    ),
  ]),
];

/// A machine detail the backend could not read still has a row: an empty value
/// would read as a broken page rather than as a missing capability.
String _orUnknown(String? value, AppStrings strings) =>
    value ?? strings.text('Unknown');
