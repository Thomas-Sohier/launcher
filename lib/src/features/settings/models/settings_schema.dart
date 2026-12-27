import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/app_version.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/domain/home_order.dart';
import 'package:switch_launcher/src/domain/led_mode.dart';
import 'package:switch_launcher/src/domain/rumble_intensity.dart';
import 'package:switch_launcher/src/domain/update_channel.dart';
import 'package:switch_launcher/src/features/battery/models/charge_limit.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/models/library_filter.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/features/network/models/wireguard_state.dart';
import 'package:switch_launcher/src/features/profile/models/profile_avatar.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/settings/models/connections_hub.dart';
import 'package:switch_launcher/src/features/settings/models/energy_help.dart';
import 'package:switch_launcher/src/features/settings/models/machine_capabilities.dart';
import 'package:switch_launcher/src/features/settings/models/machine_values.dart';
import 'package:switch_launcher/src/features/settings/models/settings_row_action.dart';
import 'package:switch_launcher/src/features/settings/models/settings_view.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/features/update/models/app_update.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/editing/row_editor.dart';

typedef RowValue =
    String Function(SettingsView v, Settings s, AppStrings strings);

/// How the control of a row is drawn. [auto] follows its kind: a switch, a
/// stepper `‹ value ›`, or a line that opens or runs something.
enum RowLook {
  auto,

  /// Number: a level the finger drags.
  slider,

  /// Choice: every option side by side; a stepper past [maxSegments].
  segments,

  /// Accent: a grid of colours.
  swatches;

  static const maxSegments = 4;
  static const swatchColumns = 3;
}

/// Names a category in the code, whatever its texts read.
enum SettingsCategoryId {
  profile,
  appearance,
  home,
  audio,
  performance,
  library,
  applications,
  controllers,
  power,
  connections,
  system,
}

/// Names the rows and headings the code aims at; the others have none.
enum SettingsRowId {
  activityStatistics,
  connectedControllers,
  virtualController,
  automaticSources,
  steamLibrary,
  flatpakApplications,
  emulation,
  desktopEntries,
  localGameFolders,
  gameFolders,
  refreshCatalogue,
  softwareUpdate,
  systemInformation,
  systemHealth,
  resetSettings,
  wireless,
  wifi,
  bluetooth,
  airplane,
  networksNearby,
  refreshNetworks,
  wireGuardVpn,
  wireGuard,
  importTunnel,
  importTunnelFromPhone,
  bluetoothPeripherals,
  fullLists,
  wifiNetworks,
  bluetoothDevices,
  wireGuardTunnels,
}

class RowDef {
  const RowDef(
    this.label, {
    this.id,
    this.figure = true,
    this.value,
    this.action,
    this.editor,
    this.toggle,
    this.isSectionHeading = false,
    this.navigates = false,
    this.isCommand = false,
    this.opensKeyboard = false,
    this.description,
    this.enabledWhen,
    this.needs,
    this.subRows = const [],
    this.browsableSubPage = false,
    this.look = RowLook.auto,
    this.icon,
    this.machine,
    this.machineEditor,
    this.unavailable,
    this.divided = true,
    this.title,
    this.underSwitch,
    this.slot,
    this.besidePrevious = false,
    this.help = const [],
    this.forecast,
  }) : assert(machine == null || machineEditor != null);

  /// Names the row in the schema; displayed too without a [title].
  final String label;

  /// Set on the rows the code aims at.
  final SettingsRowId? id;

  /// Its [value] is read digit by digit, not as a name.
  final bool figure;

  /// What is displayed when it is not [label] (an AppStrings key).
  final String? title;

  String get displayLabel => title ?? label;

  /// On a section heading: drawn at the end of its line, a summary of the
  /// section.
  final RowValue? value;
  final SettingsRowAction? action;

  /// A multi-value setting: A holds the focus on the row, the arrows change
  /// the value, A saves it and B puts it back. Its label replaces [value].
  final RowEditor<Settings>? editor;
  final bool isSectionHeading;

  /// The action opens a sub-screen or panel rather than changing a value.
  final bool navigates;

  /// The action runs at once (rescan, refresh) and changes no setting.
  final bool isCommand;

  /// The action asks for a text with the virtual keyboard.
  final bool opensKeyboard;

  /// Short help, an AppStrings key; only on settings that are not obvious.
  final String? description;

  /// The row only has an effect while this holds (volume needs sound
  /// effects); null means always.
  final bool Function(Settings settings)? enabledWhen;

  /// A detail of the switch above: absent while this is false, and boxed with
  /// its neighbours that have one while it holds.
  final bool Function(Settings settings)? underSwitch;

  /// Place of a network or device on the Connections page: the row only exists
  /// while something takes it, and does what that thing allows.
  final HubSlot? slot;

  /// The row exists only on machines that pass this; null means all.
  final bool Function(MachineCapabilities machine)? needs;

  final RowLook look;

  /// Drawn before the label.
  final IconData? icon;

  /// A value the machine keeps and how it is set, as [editor] does for the
  /// configuration. A [RowLook.slider] applies while the arrows move it.
  final MachineSetting? machine;
  final RowEditor<SettingsView>? machineEditor;

  /// Why the machine cannot do it now (an AppStrings key), null when it can.
  /// The row stays in place, dimmed with the reason, takes the cursor, and A
  /// only plays the boundary sound.
  final String? Function(SettingsView view)? unavailable;

  /// Drawn on the line of the row before it, on its right: ←/→ go from one to
  /// the other, ↑/↓ leave the line.
  final bool besidePrevious;

  /// What the "+" key explains, one AppStrings key per paragraph; empty: the
  /// key keeps its usual meaning.
  final List<String> help;

  /// Under a slider: what its value, being set or saved, would lead to. Empty
  /// while nothing is known.
  final String Function(
    SettingsView view,
    Settings settings,
    int position,
    AppStrings strings,
  )?
  forecast;

  /// On a section heading: a rule separates it from what comes before.
  final bool divided;

  /// Flipped by a press, without entering the row.
  bool get isSwitch =>
      toggle != null ||
      switch (action) {
        SettingsRowAction.toggleChargeLimit ||
        SettingsRowAction.toggleWifi ||
        SettingsRowAction.toggleBluetooth ||
        SettingsRowAction.toggleAirplane ||
        SettingsRowAction.toggleNightMode ||
        SettingsRowAction.toggleMicrophoneMute ||
        SettingsRowAction.toggleHdr ||
        SettingsRowAction.toggleTouchpad ||
        SettingsRowAction.toggleGyroscope => true,
        _ => false,
      };

  /// Nested rows opened in a declarative sub-menu when this row is activated.
  final List<RowDef> subRows;

  /// When [subRows] is non-empty, marks the sub-menu as read-only browsable
  /// (every non-heading row takes focus so the controller can scroll it).
  final bool browsableSubPage;

  /// Whether activating this row opens a declarative nested sub-menu.
  bool get isSubMenu => subRows.isNotEmpty;

  bool isShown([MachineCapabilities machine = const MachineCapabilities()]) =>
      needs?.call(machine) ?? true;

  /// Whether the row is active under [settings].
  bool isEnabled(Settings settings) =>
      (enabledWhen?.call(settings) ?? true) &&
      (underSwitch?.call(settings) ?? true);

  /// An on/off setting, drawn as a switch: A flips it and saves at once.
  final RowToggle<Settings>? toggle;

  /// State of the row's switch; null shows its value instead.
  bool? switchState(SettingsView view, Settings settings) => switch (action) {
    // The machine keeps this one, not the configuration.
    SettingsRowAction.toggleChargeLimit => view.chargeLimit == ChargeLimit.on,
    SettingsRowAction.toggleWifi => view.radios.wifi,
    SettingsRowAction.toggleBluetooth => view.radios.bluetooth,
    SettingsRowAction.toggleAirplane => view.radios.airplane,
    SettingsRowAction.toggleNightMode => _toggleOn(
      view.machine.toggles.nightMode,
    ),
    // The row mutes; the system says whether the microphone is live.
    SettingsRowAction.toggleMicrophoneMute =>
      view.machine.toggles.microphone == const ToggleReady(on: false),
    SettingsRowAction.toggleHdr => _toggleOn(view.machine.toggles.hdr),
    SettingsRowAction.toggleTouchpad => view.machine.sensors.touchpad ?? false,
    SettingsRowAction.toggleGyroscope =>
      view.machine.sensors.gyroscope ?? false,
    _ => toggle?.read(settings),
  };

  /// Informational rows and section headings are skipped by controller focus.
  bool get isSelectable =>
      (action != null ||
          editor != null ||
          machineEditor != null ||
          unavailable != null ||
          toggle != null ||
          slot != null ||
          isSubMenu) &&
      !isSectionHeading;

  /// Indexes of [subRows] that can take controller focus under [settings].
  List<int> selectableSubRowIndexesFor(
    Settings settings, [
    MachineCapabilities machine = const MachineCapabilities(),
  ]) => selectableRowIndexesIn(
    subRows,
    settings,
    machine,
    browsable: browsableSubPage,
  );
}

bool _toggleOn(SystemToggleState state) => state == const ToggleReady(on: true);

/// Whether row [index] in [rows] should be rendered on [machine]. A section
/// heading is shown only when at least one non-heading row before the next
/// heading is shown.
bool isRowVisibleInList(
  List<RowDef> rows,
  int index,
  MachineCapabilities machine,
) {
  final row = rows[index];
  if (row.isSectionHeading) {
    for (var i = index + 1; i < rows.length; i++) {
      if (rows[i].isSectionHeading) break;
      if (rows[i].isShown(machine)) return true;
    }
    return false;
  }
  return row.isShown(machine);
}

/// Indexes of [rows] that can take controller focus under [settings] on
/// [machine].
List<int> selectableRowIndexesIn(
  List<RowDef> rows,
  Settings settings,
  MachineCapabilities machine, {
  bool browsable = false,
}) => [
  for (var i = 0; i < rows.length; i++)
    if ((rows[i].isSelectable || (browsable && !rows[i].isSectionHeading)) &&
        rows[i].isEnabled(settings) &&
        rows[i].isShown(machine))
      i,
];

class CatDef {
  const CatDef(
    this.id,
    this.title,
    this.icon,
    this.rows, {
    this.zone = 'System',
    this.subtitle,
    this.listsApplications = false,
    this.embedsGameConfig = false,
    String? label,
  }) : label = label ?? title;

  /// Sidebar zone label (AppStrings key).
  final String zone;

  final SettingsCategoryId id;

  /// Names the category in the schema; [label] is what is displayed.
  final String title;

  /// Under the heading of the category (AppStrings key).
  final String? subtitle;

  /// AppStrings key.
  final String label;
  final IconData icon;
  final List<RowDef> rows;

  /// The content is the list of the added applications instead of [rows].
  final bool listsApplications;

  /// The content is the game configuration (`GameConfigEmbeddedView`)
  /// instead of [rows].
  final bool embedsGameConfig;

  /// Whether at least one row of this category is shown on [machine].
  bool isShown([MachineCapabilities machine = const MachineCapabilities()]) =>
      embedsGameConfig ||
      listsApplications ||
      rows.any((row) => !row.isSectionHeading && row.isShown(machine));

  /// The rows that take the cursor: those inactive under [settings]
  /// (`enabledWhen`) or hidden on this machine are skipped.
  List<int> selectableRowIndexesFor(
    Settings settings, [
    MachineCapabilities machine = const MachineCapabilities(),
  ]) => selectableRowIndexesIn(rows, settings, machine);
}

const settingsAccentChoices = <({String label, Color color})>[
  (label: 'Cyan Bazzite', color: Color(0xFF38BDF8)),
  (label: 'Steam Blue', color: Color(0xFF60A5FA)),
  (label: 'Emerald', color: Color(0xFF34D399)),
  (label: 'Amber', color: Color(0xFFFBBF24)),
  (label: 'Coral', color: Color(0xFFFB7185)),
  (label: 'Violet', color: Color(0xFFA78BFA)),
];

/// Another ratio written in the configuration is kept and shown as it is.
const settingsTileRatioChoices = <({String label, double ratio})>[
  (label: 'Square', ratio: 1),
  (label: 'Portrait', ratio: 3 / 4),
  (label: 'Wide', ratio: 16 / 9),
];

String _tileRatioLabel(double ratio) {
  for (final (width, height) in const [(4, 3), (3, 2), (2, 3), (21, 9)]) {
    if ((ratio - width / height).abs() < .01) return '$width:$height';
  }
  return ratio.toStringAsFixed(2);
}

String percentLabel(int percent, AppStrings strings) => '$percent %';

String screenOffLabel(int minutes, AppStrings strings) =>
    minutes == 0 ? strings.text('Never') : '$minutes min';

String lowBatteryWarningLabel(int percent, AppStrings strings) =>
    percent == 0 ? strings.text('Warning off') : '$percent %';

String ecoFpsLabel(int fps, AppStrings strings) => strings.framesPerSecond(fps);

String _ecoThresholdLabel(int percent, AppStrings strings) => '≤ $percent %';

String ecoTdpLabel(int watts, AppStrings strings) => '$watts W';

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

/// Clock row choices; null hides the clock.
const _clockChoices = <ClockFormat?>[ClockFormat.h24, ClockFormat.h12, null];

String _clockChoiceLabel(ClockFormat? format, AppStrings strings) =>
    strings.text(switch (format) {
      null => 'Hidden',
      ClockFormat.h24 => '24 h',
      ClockFormat.h12 => '12 h',
    });

/// Each language under its own name, whichever is in use.
const _languageNames = {'fr': 'Français', 'en': 'English'};

/// The avatars the Picture row offers; a picture or another colour is custom.
final _avatarChoices = <ProfileAvatar>[
  const AutomaticAvatar(),
  for (final preset in profileAvatarPresets) ColourAvatar(preset.color),
];

final _avatarEditor = ChoiceEditor<Settings, ProfileAvatar>(
  options: _avatarChoices,
  isCurrent: (s, avatar) => parseProfileAvatar(s.user.avatar) == avatar,
  apply: (s, avatar) => s.copyWith(
    user: s.user.copyWith(
      avatar: encodeProfileAvatar(avatar),
      clearAvatar: avatar is AutomaticAvatar,
    ),
  ),
  optionLabel: profileAvatarLabel,
  customLabel: (s, strings) =>
      profileAvatarLabel(parseProfileAvatar(s.user.avatar), strings),
);

final _languageEditor = ChoiceEditor<Settings, String>(
  options: ['auto', ..._languageNames.keys],
  isCurrent: (s, language) => s.language == language,
  apply: (s, language) => s.copyWith(language: language),
  optionLabel: (language, strings) =>
      _languageNames[language] ?? strings.text('Automatic'),
);

final _updateChannelEditor = ChoiceEditor<Settings, UpdateChannel>(
  options: UpdateChannel.values,
  isCurrent: (s, channel) => s.updateChannel == channel,
  apply: (s, channel) => s.copyWith(updateChannel: channel),
  optionLabel: (channel, strings) => strings.text(switch (channel) {
    UpdateChannel.stable => 'Stable',
    UpdateChannel.beta => 'Beta',
  }),
);

final _accentEditor = ChoiceEditor<Settings, ({String label, Color color})>(
  options: settingsAccentChoices,
  isCurrent: (s, choice) => s.accent == choice.color,
  apply: (s, choice) => s.copyWith(accent: choice.color),
  optionLabel: (choice, strings) => strings.text(choice.label),
);

final _tileRatioEditor = ChoiceEditor<Settings, ({String label, double ratio})>(
  options: settingsTileRatioChoices,
  isCurrent: (s, choice) => (choice.ratio - s.home.tileAspectRatio).abs() < .01,
  apply: (s, choice) =>
      s.copyWith(home: s.home.copyWith(tileAspectRatio: choice.ratio)),
  optionLabel: (choice, strings) => strings.text(choice.label),
  customLabel: (s, strings) => _tileRatioLabel(s.home.tileAspectRatio),
);

final _screenOffEditor = ChoiceEditor<Settings, int>(
  options: EnergySettings.screenOffChoices,
  isCurrent: (s, minutes) => s.energy.screenOffMinutes == minutes,
  apply: (s, minutes) =>
      s.copyWith(energy: s.energy.copyWith(screenOffMinutes: minutes)),
  optionLabel: screenOffLabel,
  customLabel: (s, strings) =>
      screenOffLabel(s.energy.screenOffMinutes, strings),
);

final _autoSleepEditor = ChoiceEditor<Settings, int>(
  options: EnergySettings.autoSleepChoices,
  isCurrent: (s, minutes) => s.energy.autoSleepMinutes == minutes,
  apply: (s, minutes) =>
      s.copyWith(energy: s.energy.copyWith(autoSleepMinutes: minutes)),
  optionLabel: screenOffLabel,
  customLabel: (s, strings) =>
      screenOffLabel(s.energy.autoSleepMinutes, strings),
);

final _energyPresetEditor = ChoiceEditor<Settings, EnergyPreset>(
  options: EnergyPreset.values,
  isCurrent: (s, preset) => preset.matches(s),
  apply: (s, preset) => preset.apply(s),
  optionLabel: (preset, strings) => strings.text(switch (preset) {
    EnergyPreset.longest => 'Longest battery life',
    EnergyPreset.balanced => 'Balanced',
    EnergyPreset.performance => 'Performance',
  }),
);

const _panelSavingLabels = ['Off', 'Light', 'Moderate', 'Strong', 'Maximum'];

String _ecoBrightnessLabel(int percent, AppStrings strings) =>
    percent >= BatteryEcoSettings.maxBrightnessPercent
    ? strings.text('Unchanged')
    : percentLabel(percent, strings);

/// What the battery lasts at [tdpWatts], or what [percent] of it does.
String _batteryForecast(
  SettingsView view,
  AppStrings strings,
  int tdpWatts, {
  int? percent,
}) {
  final forecast = view.energyForecast;
  final watts = forecast.wattsAt(tdpWatts);
  if (watts == null) return '';
  return strings.batteryForecast(
    watts,
    left: percent == null ? null : forecast.lifeAt(tdpWatts, percent: percent),
    fullCharge: forecast.lifeAt(tdpWatts),
  );
}

final _ledModeEditor = ChoiceEditor<Settings, LedMode>(
  options: LedMode.values,
  isCurrent: (s, mode) => s.ledMode == mode,
  apply: (s, mode) => s.copyWith(ledMode: mode),
  optionLabel: (mode, strings) => switch (mode) {
    LedMode.off => strings.text('Rings unlit'),
    LedMode.accent => strings.text('Accent color'),
    LedMode.white => strings.text('White'),
  },
);

final _rumbleIntensityEditor = ChoiceEditor<Settings, RumbleIntensity>(
  options: RumbleIntensity.values,
  isCurrent: (s, intensity) => s.rumbleIntensity == intensity,
  apply: (s, intensity) => s.copyWith(rumbleIntensity: intensity),
  optionLabel: (intensity, strings) => switch (intensity) {
    RumbleIntensity.off => strings.text('No vibration'),
    RumbleIntensity.low => strings.text('Low'),
    RumbleIntensity.medium => strings.text('Moderate'),
    RumbleIntensity.high => strings.text('Strong'),
  },
);

final _lowBatteryWarningEditor = ChoiceEditor<Settings, int>(
  options: EnergySettings.lowBatteryWarningChoices,
  isCurrent: (s, percent) => s.energy.lowBatteryWarningPercent == percent,
  apply: (s, percent) =>
      s.copyWith(energy: s.energy.copyWith(lowBatteryWarningPercent: percent)),
  optionLabel: lowBatteryWarningLabel,
  customLabel: (s, strings) =>
      lowBatteryWarningLabel(s.energy.lowBatteryWarningPercent, strings),
);

final _lowControllerBatteryWarningEditor = ChoiceEditor<Settings, int>(
  options: EnergySettings.lowBatteryWarningChoices,
  isCurrent: (s, percent) =>
      s.energy.lowControllerBatteryWarningPercent == percent,
  apply: (s, percent) => s.copyWith(
    energy: s.energy.copyWith(lowControllerBatteryWarningPercent: percent),
  ),
  optionLabel: lowBatteryWarningLabel,
  customLabel: (s, strings) => lowBatteryWarningLabel(
    s.energy.lowControllerBatteryWarningPercent,
    strings,
  ),
);

final _ecoFpsEditor = ChoiceEditor<Settings, int>(
  options: BatteryEcoSettings.fpsChoices,
  isCurrent: (s, fps) => s.eco.fpsLimit == fps,
  apply: (s, fps) => s.copyWith(eco: s.eco.copyWith(fpsLimit: fps)),
  optionLabel: ecoFpsLabel,
  customLabel: (s, strings) => ecoFpsLabel(s.eco.fpsLimit, strings),
);

final _panelSavingEditor = NumberEditor<Settings>(
  minimum: 0,
  maximum: EnergySettings.maxPanelSavingLevel,
  largeStep: 0,
  format: (level, strings) => strings.text(
    _panelSavingLabels[level.clamp(0, _panelSavingLabels.length - 1)],
  ),
  read: (s) => s.energy.panelSavingLevel,
  apply: (s, level) =>
      s.copyWith(energy: s.energy.copyWith(panelSavingLevel: level)),
);

String _refreshLabel(int hz, AppStrings strings) => '$hz Hz';

final _acRefreshEditor = ChoiceEditor<Settings, int>(
  options: PowerProfileSettings.refreshChoices,
  isCurrent: (s, hz) => s.powerProfile.acRefreshRate == hz,
  apply: (s, hz) =>
      s.copyWith(powerProfile: s.powerProfile.copyWith(acRefreshRate: hz)),
  optionLabel: _refreshLabel,
  customLabel: (s, strings) =>
      _refreshLabel(s.powerProfile.acRefreshRate, strings),
);

final _batteryRefreshEditor = ChoiceEditor<Settings, int>(
  options: PowerProfileSettings.refreshChoices,
  isCurrent: (s, hz) => s.powerProfile.batteryRefreshRate == hz,
  apply: (s, hz) =>
      s.copyWith(powerProfile: s.powerProfile.copyWith(batteryRefreshRate: hz)),
  optionLabel: _refreshLabel,
  customLabel: (s, strings) =>
      _refreshLabel(s.powerProfile.batteryRefreshRate, strings),
);

/// Read only, as the other values of the machine: `SettingsActions` writes it.
final _virtualControllerEditor = ChoiceEditor<SettingsView, GamepadTarget>(
  options: GamepadTarget.values,
  isCurrent: (v, target) => v.machine.targetGamepad == target,
  apply: (v, target) => v,
  optionLabel: (target, strings) => switch (target) {
    GamepadTarget.xb360 => 'Xbox 360',
    GamepadTarget.ds5 => strings.text('DualSense (Gyro + touchpad)'),
  },
);

/// None, or every source; any other mix is custom. Folder names this version
/// does not know are kept by both.
final _folderSourcesEditor = ChoiceEditor<Settings, bool>(
  options: const [false, true],
  isCurrent: (s, all) =>
      CatalogOrganizer.grouped(s.home.folderSources).length ==
      (all ? LibraryFilter.folders.length : 0),
  apply: (s, all) => s.copyWith(
    home: s.home.copyWith(
      folderSources: {
        ...s.home.folderSources.where(
          (name) => !CatalogOrganizer.isKnown(name),
        ),
        if (all) ...LibraryFilter.folders.map((category) => category.name),
      },
    ),
  ),
  optionLabel: (all, strings) => strings.text(all ? 'All sources' : 'None'),
  customLabel: (s, strings) =>
      folderSourcesLabel(s.home.folderSources, strings),
);

final _homeOrderEditor = ChoiceEditor<Settings, HomeOrder>(
  options: HomeOrder.values,
  isCurrent: (s, order) => s.home.order == order,
  apply: (s, order) => s.copyWith(home: s.home.copyWith(order: order)),
  optionLabel: homeOrderLabel,
);

final _clockEditor = ChoiceEditor<Settings, ClockFormat?>(
  options: _clockChoices,
  isCurrent: (s, format) => format == null
      ? !s.statusBar.showClock
      : s.statusBar.showClock && s.statusBar.clockFormat == format,
  apply: (s, format) => format == null
      ? s.copyWith(statusBar: s.statusBar.copyWith(showClock: false))
      : s.copyWith(
          statusBar: s.statusBar.copyWith(showClock: true, clockFormat: format),
        ),
  optionLabel: _clockChoiceLabel,
);

/// What starts a `.exe`. Another command written in the configuration is kept
/// and shown as it is.
final _runnerEditor = ChoiceEditor<Settings, String>(
  options: const ['', 'umu-run', 'wine'],
  isCurrent: (s, runner) => s.sources.exeRunner == runner,
  apply: (s, runner) =>
      s.copyWith(sources: s.sources.copyWith(exeRunner: runner)),
  optionLabel: (runner, strings) => switch (runner) {
    '' => strings.text('Turned off'),
    'wine' => 'Wine',
    _ => runner,
  },
  customLabel: (s, strings) => s.sources.exeRunner,
);

/// Windows starts them by itself; other platforms have no game library.
String? _noRunner(SettingsView v) => switch (v.windowsGames) {
  'Native' => 'Not needed: Windows starts them itself',
  'Unavailable' => 'Not available on this machine',
  _ => null,
};

String autoEcoSummary(SettingsView v, Settings s, AppStrings strings) =>
    s.eco.enabled
    ? '≤ ${s.eco.thresholdPercent} % → ${s.eco.tdpWatts} W · '
          '${ecoFpsLabel(s.eco.fpsLimit, strings)}'
    : strings.text('Turned off');

String acBatterySummary(SettingsView v, Settings s, AppStrings strings) =>
    s.powerProfile.enabled
    ? '${strings.text('AC')} ${s.powerProfile.acTdpWatts} W/${s.powerProfile.acRefreshRate} Hz · '
          '${strings.text('Bat.')} ${s.powerProfile.batteryTdpWatts} W/${s.powerProfile.batteryRefreshRate} Hz'
    : strings.text('Turned off');

String _controllerCount(SettingsView v, Settings s, AppStrings strings) =>
    strings.activeControllers(v.gamepadCount);

String _ledSummary(SettingsView v, Settings s, AppStrings strings) =>
    v.capabilities.ledControl
    ? strings.text(switch (s.ledMode) {
        LedMode.off => 'Rings off',
        LedMode.accent => 'Synced to accent',
        LedMode.white => 'White rings',
      })
    : '';

String appUpdateSummary(SettingsView v, Settings s, AppStrings strings) =>
    switch (v.appUpdate) {
      AppUpdateIdle() => strings.text('Check for updates'),
      AppUpdateChecking() => strings.text('Checking…'),
      AppUpdateUpToDate() => strings.text('Up to date'),
      AppUpdateAvailable(:final update) => strings.installUpdate(
        update.version,
      ),
      AppUpdateInstalling(:final stage, :final progress) => switch (stage) {
        UpdateInstallStage.downloading =>
          progress != null
              ? strings.downloadingProgress((progress * 100).round())
              : strings.text('Downloading…'),
        UpdateInstallStage.verifying => strings.text('Verifying…'),
        UpdateInstallStage.installing => strings.text('Installing…'),
        UpdateInstallStage.restarting => strings.text('Restarting…'),
      },
      AppUpdateError(:final update) =>
        update != null
            ? strings.installUpdate(update.version)
            : strings.text('Retry'),
    };

String activityStatsSummary(SettingsView v, Settings s, AppStrings strings) {
  final stats = v.activityStats;
  if (stats.playedGamesCount == 0) return strings.text('No activity yet');
  if (stats.totalPlayTime.inMinutes >= 1) {
    return '${strings.durationCompact(stats.totalPlayTime)} · '
        '${strings.gameCount(stats.playedGamesCount)}';
  }
  return strings.gameCount(stats.playedGamesCount);
}

String externalStorageSummary(SettingsView v, Settings s, AppStrings strings) {
  final removable = v.system.volumes.where((vol) => vol.isRemovable).toList();
  if (removable.isEmpty) return strings.text('None');
  return removable
      .map(
        (vol) =>
            '${vol.label} (${strings.diskFree(vol.freeBytes, vol.totalBytes)})',
      )
      .join(' · ');
}

String systemInfoSummary(SettingsView v, Settings s, AppStrings strings) {
  final parts = <String>[
    if (v.system.operatingSystem case final os? when os.isNotEmpty)
      os
    else if (v.system.machine case final machine? when machine.isNotEmpty)
      machine,
    if (v.screenSize case final size?) strings.resolution(size),
  ];
  return parts.isEmpty ? strings.text('Unknown') : parts.join(' · ');
}

String wifiSummary(SettingsView v, Settings s, AppStrings strings) {
  switch (v.wifi) {
    case WifiUnavailable():
      return strings.text('Unavailable');
    case WifiOff():
      return strings.text('Turned off');
    case WifiReady(:final networks):
      final inUse = networks
          .where((n) => n.link != ConnectionLink.disconnected)
          .firstOrNull;
      return inUse?.ssid ?? strings.text('Not connected');
  }
}

String bluetoothSummary(SettingsView v, Settings s, AppStrings strings) {
  switch (v.bluetooth) {
    case BluetoothUnavailable() || BluetoothError():
      return strings.text('Unavailable');
    case BluetoothPoweredOff():
      return strings.text('Turned off');
    case BluetoothReady(:final devices):
      final names = devices.where((d) => d.connected).map((d) => d.name);
      return names.isEmpty ? strings.text('Not connected') : names.join(', ');
  }
}

String wireGuardSummary(SettingsView v, Settings s, AppStrings strings) {
  switch (v.wireGuard) {
    case WireGuardUnavailable():
      return strings.text('Unavailable');
    case WireGuardReady(:final tunnels):
      final names = tunnels.where((t) => t.isUp).map((t) => t.name);
      return names.isEmpty ? strings.text('Turned off') : names.join(', ');
  }
}

/// Reason a row of the machine is dimmed; null when [ready].
String? _machineReason(SettingsView v, {required bool ready}) => ready
    ? null
    : v.machine.loaded
    ? 'Not available on this machine'
    : 'In progress…';

String? _toggleReason(SystemToggleState state) => switch (state) {
  ToggleReady() => null,
  ToggleUnknown() => 'In progress…',
  ToggleUnavailable() => 'Not available on this machine',
};

String? _sensorReason(SettingsView v, PadSensor sensor) =>
    _machineReason(v, ready: v.machine.sensors[sensor] != null);

String? _refreshRateReason(SettingsView v) =>
    _machineReason(v, ready: v.machine.screenRates.isNotEmpty);

String? _noWifiRadio(SettingsView v) =>
    v.radios.wifi == null ? 'Unavailable' : null;

String? _noBluetoothRadio(SettingsView v) =>
    v.radios.bluetooth == null ? 'Unavailable' : null;

String? _noRadio(SettingsView v) =>
    v.radios.airplane == null ? 'Unavailable' : null;

String? _noWifiScan(SettingsView v) => switch (v.wifi) {
  WifiReady() => null,
  WifiOff() => 'Wi-Fi is turned off',
  WifiUnavailable() => 'Unavailable',
};

String? _noWireGuard(SettingsView v) => v.wireGuard is WireGuardUnavailable
    ? 'NetworkManager does not run here.'
    : null;

String? _noTunnel(SettingsView v) =>
    _noWireGuard(v) ??
    (v.wireGuard.tunnels.isEmpty
        ? 'No tunnel set up'
        : v.radios.airplane ?? false
        ? 'Turned off by airplane mode'
        : null);

List<WireGuardTunnel> _tunnelsOf(SettingsView v) => v.wireGuard.tunnels;

NumberEditor<SettingsView> _levelEditor(
  double? Function(MachineValues machine) read, {
  int minimum = 5,
}) => NumberEditor<SettingsView>(
  minimum: minimum,
  maximum: 100,
  step: 5,
  largeStep: 20,
  format: percentLabel,
  read: (v) => ((read(v.machine) ?? 0) * 100).round(),
  apply: (v, percent) => v,
);

String _unavailable(SettingsView v, Settings s, AppStrings strings) =>
    strings.text('Unavailable');

bool _blanking(MachineCapabilities m) => m.screenBlanking;
bool _blankingOnBattery(MachineCapabilities m) =>
    m.screenBlanking && m.hasBattery;
bool _chargeLimit(MachineCapabilities m) => m.chargeLimit;
bool _panelSaving(MachineCapabilities m) => m.panelSaving && m.hasBattery;
bool _battery(MachineCapabilities m) => m.hasBattery;
bool _powerProfileOn(Settings s) => s.powerProfile.enabled;
bool _ecoOn(Settings s) => s.eco.enabled;
bool _guideLearning(MachineCapabilities m) => m.canLearnGuide;
bool _rumble(MachineCapabilities m) => m.rumbleControl;
bool _leds(MachineCapabilities m) => m.ledControl;
bool _controllerProfile(MachineCapabilities m) => m.hasControllerProfile;
bool _desktopMode(MachineCapabilities m) => m.hasDesktopMode;

final List<CatDef> kSettingsSchema = [
  // --- Zone: Interface -------------------------------------------------------
  CatDef(
    SettingsCategoryId.profile,
    'Profile',
    LucideIcons.user,
    zone: 'Interface',
    [
      const RowDef('Play statistics', isSectionHeading: true, divided: false),
      const RowDef(
        'Activity statistics',
        id: SettingsRowId.activityStatistics,
        value: activityStatsSummary,
        action: SettingsRowAction.openActivityStats,
        navigates: true,
      ),
      const RowDef('User session', isSectionHeading: true),
      RowDef(
        'Local playtime tracking',
        description: 'Records session duration for each application',
        toggle: RowToggle(
          read: (s) => s.trackPlayTime,
          apply: (s, {required on}) => s.copyWith(trackPlayTime: on),
        ),
      ),
      const RowDef('Identity', isSectionHeading: true),
      RowDef(
        'Name',
        value: (v, s, strings) =>
            s.user.name.trim().isEmpty ? strings.text('Not set') : s.user.name,
        action: SettingsRowAction.editUserName,
        opensKeyboard: true,
      ),
      RowDef('Picture', editor: _avatarEditor),
      RowDef(
        'Choose a picture…',
        value: (v, s, strings) => strings.text('Browse'),
        action: SettingsRowAction.pickAvatarPicture,
        navigates: true,
      ),
    ],
  ),
  CatDef(
    SettingsCategoryId.appearance,
    'Appearance',
    LucideIcons.palette,
    zone: 'Interface',
    [
      const RowDef(
        'System accent colour',
        isSectionHeading: true,
        description:
            'Applies uniformly to active tiles, segments, sliders, icons and '
            'Legion Go LED rings.',
      ),
      RowDef('Accent colour', editor: _accentEditor, look: RowLook.swatches),
      const RowDef('Readability and behaviour', isSectionHeading: true),
      RowDef(
        'Interface size',
        look: RowLook.slider,
        editor: NumberEditor<Settings>(
          minimum: (Settings.minUiScale * 100).round(),
          maximum: (Settings.maxUiScale * 100).round(),
          step: 5,
          largeStep: 25,
          format: percentLabel,
          read: (s) => (s.uiScale * 100).round(),
          apply: (s, percent) => s.copyWith(uiScale: percent / 100),
        ),
      ),
      RowDef(
        'Interface animations',
        description:
            'Smooth transitions of the drawers and the controller focus',
        toggle: RowToggle(
          read: (s) => s.animations,
          apply: (s, {required on}) => s.copyWith(animations: on),
        ),
      ),
      RowDef(
        'Complete quick menu by default',
        description:
            'Shows every expert setting (GPU, CPU, SMT) as soon as it opens',
        toggle: RowToggle(
          read: (s) => s.quickMenuComplete,
          apply: (s, {required on}) => s.copyWith(quickMenuComplete: on),
        ),
      ),
      const RowDef('Screen', isSectionHeading: true),
      RowDef(
        'Brightness',
        look: RowLook.slider,
        machine: MachineSetting.brightness,
        machineEditor: _levelEditor((m) => m.brightness),
        unavailable: (v) => v.machine.externalScreen
            ? 'Not available on this screen'
            : _machineReason(v, ready: v.machine.brightness != null),
      ),
      RowDef(
        'Night light',
        description: 'Reduces blue light in the evening',
        action: SettingsRowAction.toggleNightMode,
        unavailable: (v) => _toggleReason(v.machine.toggles.nightMode),
      ),
    ],
  ),
  CatDef(
    SettingsCategoryId.home,
    'Home',
    LucideIcons.house,
    zone: 'Interface',
    [
      const RowDef('Layout', isSectionHeading: true),
      RowDef('Folder organisation', editor: _folderSourcesEditor),
      RowDef(
        'Tile order',
        editor: _homeOrderEditor,
        description: 'Last launched first, or the order of the configuration',
      ),
      RowDef('Tile shape', editor: _tileRatioEditor, look: RowLook.segments),
      RowDef(
        'Home filters',
        description: 'Shows the bar of the sources, changed with L and R',
        toggle: RowToggle(
          read: (s) => s.home.filters,
          apply: (s, {required on}) =>
              s.copyWith(home: s.home.copyWith(filters: on)),
        ),
      ),
      const RowDef('Grid density', isSectionHeading: true),
      RowDef(
        'Tiles per row',
        editor: NumberEditor<Settings>(
          minimum: HomeSettings.minRowLimit,
          maximum: HomeSettings.maxRowLimit,
          read: (s) => s.home.rowLimit,
          apply: (s, limit) =>
              s.copyWith(home: s.home.copyWith(rowLimit: limit)),
        ),
      ),
      RowDef(
        'Grid columns',
        description: 'Tiles across the home screen and the folder grids',
        editor: NumberEditor<Settings>(
          minimum: HomeSettings.minGridColumns,
          maximum: HomeSettings.maxGridColumns,
          read: (s) => s.home.gridColumns,
          apply: (s, columns) =>
              s.copyWith(home: s.home.copyWith(gridColumns: columns)),
        ),
      ),
      const RowDef('Status bar and shortcuts', isSectionHeading: true),
      RowDef(
        'Clock in the status bar',
        editor: _clockEditor,
        look: RowLook.segments,
      ),
      RowDef(
        'Show date',
        toggle: RowToggle(
          read: (s) => s.statusBar.showDate,
          apply: (s, {required on}) =>
              s.copyWith(statusBar: s.statusBar.copyWith(showDate: on)),
        ),
      ),
      RowDef(
        'Show console battery',
        toggle: RowToggle(
          read: (s) => s.statusBar.showBattery,
          apply: (s, {required on}) =>
              s.copyWith(statusBar: s.statusBar.copyWith(showBattery: on)),
        ),
      ),
      RowDef(
        'Show TrueStrike controller battery',
        description: 'Shows the left / right level in the top bar',
        toggle: RowToggle(
          read: (s) => s.statusBar.showControllerBattery,
          apply: (s, {required on}) => s.copyWith(
            statusBar: s.statusBar.copyWith(showControllerBattery: on),
          ),
        ),
      ),
      RowDef(
        'Show the network',
        toggle: RowToggle(
          read: (s) => s.statusBar.showNetwork,
          apply: (s, {required on}) =>
              s.copyWith(statusBar: s.statusBar.copyWith(showNetwork: on)),
        ),
      ),
      RowDef(
        'Desktop mode button in the dock',
        description: 'Adds quick access to the KDE Plasma desktop',
        toggle: RowToggle(
          read: (s) => s.home.showDesktopButton,
          apply: (s, {required on}) =>
              s.copyWith(home: s.home.copyWith(showDesktopButton: on)),
        ),
        needs: _desktopMode,
      ),
    ],
  ),
  CatDef(
    SettingsCategoryId.audio,
    'Audio',
    LucideIcons.volume2,
    zone: 'Interface',
    [
      const RowDef('Output and Legion Go speakers', isSectionHeading: true),
      RowDef(
        'Output device',
        look: RowLook.segments,
        machine: MachineSetting.audioOutput,
        machineEditor: AudioRouteEditor((v) => v.machine.audioRoutes),
        unavailable: (v) =>
            _machineReason(v, ready: v.machine.audioRoutes.isNotEmpty),
      ),
      RowDef(
        'Master volume',
        icon: LucideIcons.volume2,
        look: RowLook.slider,
        machine: MachineSetting.volume,
        machineEditor: _levelEditor((m) => m.volume, minimum: 0),
        unavailable: (v) => _machineReason(v, ready: v.machine.volume != null),
      ),
      const RowDef('Input and interface effects', isSectionHeading: true),
      RowDef(
        'Mute microphone',
        description: 'Synced with the quick menu',
        action: SettingsRowAction.toggleMicrophoneMute,
        unavailable: (v) => _toggleReason(v.machine.toggles.microphone),
      ),
      RowDef(
        'Launcher sound effects',
        description: 'Discreet sounds when moving with the controller',
        toggle: RowToggle(
          read: (s) => s.sound.effects,
          apply: (s, {required on}) =>
              s.copyWith(sound: s.sound.copyWith(effects: on)),
        ),
      ),
      RowDef(
        'Effect volume',
        look: RowLook.slider,
        editor: NumberEditor<Settings>(
          minimum: 5,
          maximum: 100,
          step: 5,
          largeStep: 20,
          format: percentLabel,
          read: (s) => (s.sound.volume * 100).round(),
          apply: (s, percent) =>
              s.copyWith(sound: s.sound.copyWith(volume: percent / 100)),
        ),
        enabledWhen: (s) => s.sound.effects,
      ),
    ],
  ),

  // --- Zone: Games & apps ----------------------------------------------------
  const CatDef(
    SettingsCategoryId.performance,
    'Performance & game profiles',
    LucideIcons.gauge,
    subtitle: 'Unified Global and Per-game screen · same view as Game profile',
    [],
    zone: 'Games & apps',
    embedsGameConfig: true,
  ),
  CatDef(
    SettingsCategoryId.library,
    'Library',
    LucideIcons.gamepad2,
    subtitle:
        'Automatic sources (Steam, Flatpak, emulation) and scanned game folders',
    zone: 'Games & apps',
    [
      const RowDef(
        'Automatic sources',
        id: SettingsRowId.automaticSources,
        isSectionHeading: true,
        divided: false,
      ),
      RowDef(
        'Steam library',
        id: SettingsRowId.steamLibrary,
        description: 'Games installed with Steam',
        toggle: RowToggle(
          read: (s) => s.sources.steam,
          apply: (s, {required on}) =>
              s.copyWith(sources: s.sources.copyWith(steam: on)),
        ),
      ),
      RowDef(
        'Flatpak applications',
        id: SettingsRowId.flatpakApplications,
        description: 'Applications and launchers installed via Flatpak',
        toggle: RowToggle(
          read: (s) => s.sources.flatpak,
          apply: (s, {required on}) =>
              s.copyWith(sources: s.sources.copyWith(flatpak: on)),
        ),
      ),
      RowDef(
        'Emulation & ROMs',
        id: SettingsRowId.emulation,
        description: 'Configured emulators and system folders',
        toggle: RowToggle(
          read: (s) => s.sources.emulation,
          apply: (s, {required on}) =>
              s.copyWith(sources: s.sources.copyWith(emulation: on)),
        ),
      ),
      RowDef(
        'Desktop entries (.desktop)',
        id: SettingsRowId.desktopEntries,
        description: 'Disabled by default · includes Linux system tools',
        toggle: RowToggle(
          read: (s) => s.sources.desktop,
          apply: (s, {required on}) =>
              s.copyWith(sources: s.sources.copyWith(desktop: on)),
        ),
      ),
      const RowDef(
        'Local game folders',
        id: SettingsRowId.localGameFolders,
        isSectionHeading: true,
      ),
      // Drawn as the card listing them.
      RowDef(
        'Game folders',
        id: SettingsRowId.gameFolders,
        value: (v, s, strings) =>
            strings.folderCount(s.sources.gameFolders.length),
        action: SettingsRowAction.manageGameFolders,
        navigates: true,
      ),
      const RowDef(
        'Add a game folder…',
        icon: LucideIcons.folderPlus,
        description:
            'Automatically scans Linux executables, AppImages and .exe files',
        action: SettingsRowAction.addGameFolder,
        navigates: true,
      ),
      const RowDef('Launch and synchronisation', isSectionHeading: true),
      RowDef(
        'Windows executable runner (.exe)',
        description: 'Used to launch games from local folders on Bazzite',
        editor: _runnerEditor,
        unavailable: _noRunner,
      ),
      RowDef(
        'Close Steam after exiting a game',
        description: 'Frees RAM as soon as a Steam title closes',
        toggle: RowToggle(
          read: (s) => s.sources.closeSteamAfterGame,
          apply: (s, {required on}) =>
              s.copyWith(sources: s.sources.copyWith(closeSteamAfterGame: on)),
        ),
        enabledWhen: (s) => s.sources.steam,
      ),
      const RowDef(
        'Refresh the catalogue',
        id: SettingsRowId.refreshCatalogue,
        icon: LucideIcons.refreshCw,
        description: 'Re-indexes Steam, Flatpak, emulation and local folders',
        action: SettingsRowAction.rescanLibrary,
        isCommand: true,
      ),
      RowDef(
        'Global game configuration',
        icon: LucideIcons.gauge,
        description: 'TDP, frequency, OptiScaler, MAKO and per-game profiles',
        value: (v, s, strings) => v.globalProfileSettings == 0
            ? ''
            : strings.settingCount(v.globalProfileSettings),
        action: SettingsRowAction.openGameConfig,
        navigates: true,
      ),
    ],
  ),
  const CatDef(
    SettingsCategoryId.applications,
    'Applications',
    LucideIcons.appWindow,
    subtitle:
        'Visual list of applications, artwork and individual launch settings',
    [],
    zone: 'Games & apps',
    listsApplications: true,
  ),

  // --- Zone: Hardware & power ------------------------------------------------
  CatDef(
    SettingsCategoryId.controllers,
    'Controllers',
    LucideIcons.layoutGrid,
    subtitle:
        'TrueStrike controllers, InputPlumber, Guide button, vibration and joystick LED rings',
    zone: 'Hardware & power',
    [
      const RowDef(
        'Devices',
        title: 'Detected devices',
        value: _controllerCount,
        isSectionHeading: true,
        divided: false,
      ),
      const RowDef(
        'Connected controllers',
        id: SettingsRowId.connectedControllers,
        title: 'Open the controller manager',
        description: 'Connected controllers, Bluetooth pairing and batteries',
        action: SettingsRowAction.openControllers,
        navigates: true,
      ),
      const RowDef('Virtual profile and input', isSectionHeading: true),
      RowDef(
        'Virtual controller',
        id: SettingsRowId.virtualController,
        title: 'Default virtual controller (InputPlumber)',
        look: RowLook.segments,
        machine: MachineSetting.virtualController,
        machineEditor: _virtualControllerEditor,
        needs: _controllerProfile,
        description:
            'DualSense mode exposes the Legion Go native gyroscope and right touchpad to supported games.',
      ),
      RowDef(
        'Guide button',
        title: 'Launcher Guide button',
        icon: LucideIcons.gamepad2,
        value: (v, s, strings) => v.guideBinding.describe(),
        action: SettingsRowAction.reassignGuide,
        needs: _guideLearning,
        description: 'Short press to open the in-game overlay',
      ),
      RowDef(
        'Touchpad',
        title: 'Right touchpad active in launcher',
        action: SettingsRowAction.toggleTouchpad,
        unavailable: (v) => _sensorReason(v, PadSensor.touchpad),
        description: 'Moves the cursor in menus and desktop windows',
      ),
      RowDef(
        'Gyroscope',
        title: 'Gyroscope enabled by default',
        action: SettingsRowAction.toggleGyroscope,
        unavailable: (v) => _sensorReason(v, PadSensor.gyroscope),
        description: 'Synced with the quick menu',
      ),
      const RowDef(
        'Feedback & lighting',
        icon: LucideIcons.sparkles,
        value: _ledSummary,
        isSectionHeading: true,
      ),
      RowDef(
        'Vibration',
        title: 'Vibration intensity',
        look: RowLook.segments,
        editor: _rumbleIntensityEditor,
        needs: _rumble,
      ),
      RowDef(
        'Joystick LEDs',
        title: 'Joystick LEDs (RGB rings)',
        look: RowLook.segments,
        editor: _ledModeEditor,
        needs: _leds,
        help: joystickLedsHelp,
      ),
    ],
  ),
  CatDef(
    SettingsCategoryId.power,
    'Power & display',
    LucideIcons.zap,
    subtitle:
        '8.8″ 60/144 Hz panel, smart dock, 80 % limit, AC/Battery profile and Auto Eco mode',
    zone: 'Hardware & power',
    [
      const RowDef('Battery life', isSectionHeading: true, divided: false),
      RowDef(
        'Energy preset',
        title: 'What matters most',
        look: RowLook.segments,
        editor: _energyPresetEditor,
        needs: _battery,
        help: batteryLifeHelp,
      ),
      // Screen, dock and sleep belong to the console session: elsewhere another
      // session drives the display.
      const RowDef('Legion Go display (8.8″) and dock', isSectionHeading: true),
      RowDef(
        'Native refresh rate',
        look: RowLook.segments,
        machine: MachineSetting.refreshRate,
        machineEditor: RefreshRateEditor((v) => v.machine),
        unavailable: _refreshRateReason,
        needs: _blanking,
        help: refreshRateHelp,
      ),
      RowDef(
        'HDR',
        action: SettingsRowAction.toggleHdr,
        unavailable: (v) => _toggleReason(v.machine.toggles.hdr),
        needs: _blanking,
        description: 'Synced with the quick menu',
      ),
      RowDef(
        'Smart dock mode',
        toggle: RowToggle(
          read: (s) => s.energy.smartDock,
          apply: (s, {required on}) =>
              s.copyWith(energy: s.energy.copyWith(smartDock: on)),
        ),
        needs: _blanking,
        help: smartDockHelp,
        description:
            'Turns off the internal display and routes audio to HDMI when an external display is detected',
      ),
      RowDef(
        'Screen off',
        editor: _screenOffEditor,
        needs: _blanking,
        help: screenOffHelp,
        description: 'Idle on the home screen · the console stays awake',
      ),
      RowDef(
        'Auto sleep',
        title: 'Automatic sleep',
        editor: _autoSleepEditor,
        needs: _blankingOnBattery,
        help: autoSleepHelp,
        description: 'On battery after the screen turns off',
      ),
      RowDef(
        'Panel backlight saving',
        editor: _panelSavingEditor,
        needs: _panelSaving,
        help: panelSavingHelp,
        description:
            'On battery · lowers the backlight, colours shift a little',
      ),
      const RowDef('Battery', isSectionHeading: true),
      const RowDef(
        'Charge limit',
        title: 'Limit charge to 80 %',
        action: SettingsRowAction.toggleChargeLimit,
        needs: _chargeLimit,
        help: chargeLimitHelp,
        description:
            'Preserves battery health while the Legion Go stays plugged in or docked',
      ),
      RowDef(
        'Low battery warning',
        title: 'Low battery warning (console)',
        editor: _lowBatteryWarningEditor,
        needs: _battery,
      ),
      RowDef(
        'Controller low battery warning',
        title: 'Low battery warning (TrueStrike controllers)',
        editor: _lowControllerBatteryWarningEditor,
        description: 'Monitors the left and right controllers separately',
      ),
      const RowDef(
        'AC / Battery',
        title: 'AC / Battery profile',
        value: acBatterySummary,
        isSectionHeading: true,
      ),
      RowDef(
        'AC / Battery profile',
        title: 'Automatic AC / Battery switching',
        toggle: RowToggle(
          read: (s) => s.powerProfile.enabled,
          apply: (s, {required on}) =>
              s.copyWith(powerProfile: s.powerProfile.copyWith(enabled: on)),
        ),
        needs: _battery,
        help: powerSourceHelp,
        description:
            'Adjusts TDP and refresh rate to the power source; on battery, the lower of this and the game profile applies',
      ),
      RowDef(
        'AC TDP',
        title: 'TDP on AC',
        look: RowLook.slider,
        needs: _battery,
        underSwitch: _powerProfileOn,
        help: mainsTdpHelp,
        editor: NumberEditor<Settings>(
          minimum: PowerProfileSettings.minTdpWatts,
          maximum: PowerProfileSettings.maxTdpWatts,
          format: ecoTdpLabel,
          read: (s) => s.powerProfile.acTdpWatts,
          apply: (s, watts) => s.copyWith(
            powerProfile: s.powerProfile.copyWith(acTdpWatts: watts),
          ),
        ),
      ),
      RowDef(
        'AC refresh rate',
        title: 'Refresh rate on AC',
        look: RowLook.segments,
        needs: _battery,
        underSwitch: _powerProfileOn,
        editor: _acRefreshEditor,
        help: refreshRateHelp,
      ),
      RowDef(
        'Battery TDP',
        title: 'TDP on battery',
        look: RowLook.slider,
        needs: _battery,
        underSwitch: _powerProfileOn,
        help: batteryTdpHelp,
        forecast: (view, settings, watts, strings) =>
            _batteryForecast(view, strings, watts),
        editor: NumberEditor<Settings>(
          minimum: PowerProfileSettings.minTdpWatts,
          maximum: PowerProfileSettings.maxTdpWatts,
          format: ecoTdpLabel,
          read: (s) => s.powerProfile.batteryTdpWatts,
          apply: (s, watts) => s.copyWith(
            powerProfile: s.powerProfile.copyWith(batteryTdpWatts: watts),
          ),
        ),
      ),
      RowDef(
        'Battery refresh rate',
        title: 'Refresh rate on battery',
        look: RowLook.segments,
        needs: _battery,
        underSwitch: _powerProfileOn,
        editor: _batteryRefreshEditor,
        help: batteryRefreshHelp,
      ),
      const RowDef(
        'Eco',
        title: 'Automatic Eco mode',
        value: autoEcoSummary,
        isSectionHeading: true,
      ),
      RowDef(
        'Auto eco mode',
        title: 'Enable Eco mode below a battery threshold',
        toggle: RowToggle(
          read: (s) => s.eco.enabled,
          apply: (s, {required on}) =>
              s.copyWith(eco: s.eco.copyWith(enabled: on)),
        ),
        needs: _battery,
        help: ecoModeHelp,
        description:
            'Automatically caps power and frame rate to finish your session',
      ),
      RowDef(
        'Eco threshold',
        title: 'Trigger threshold',
        look: RowLook.slider,
        needs: _battery,
        underSwitch: _ecoOn,
        help: ecoThresholdHelp,
        editor: NumberEditor<Settings>(
          minimum: BatteryEcoSettings.minThresholdPercent,
          maximum: BatteryEcoSettings.maxThresholdPercent,
          step: 5,
          format: _ecoThresholdLabel,
          read: (s) => s.eco.thresholdPercent,
          apply: (s, percent) =>
              s.copyWith(eco: s.eco.copyWith(thresholdPercent: percent)),
        ),
      ),
      RowDef(
        'Eco TDP',
        title: 'TDP cap in Eco mode',
        look: RowLook.slider,
        needs: _battery,
        underSwitch: _ecoOn,
        help: ecoTdpHelp,
        forecast: (view, settings, watts, strings) => _batteryForecast(
          view,
          strings,
          watts,
          percent: settings.eco.thresholdPercent,
        ),
        editor: NumberEditor<Settings>(
          minimum: BatteryEcoSettings.minTdpWatts,
          maximum: BatteryEcoSettings.maxTdpWatts,
          format: ecoTdpLabel,
          read: (s) => s.eco.tdpWatts,
          apply: (s, watts) => s.copyWith(eco: s.eco.copyWith(tdpWatts: watts)),
        ),
      ),
      RowDef(
        'Eco FPS limit',
        title: 'Frame rate limit in Eco mode',
        needs: _battery,
        underSwitch: _ecoOn,
        editor: _ecoFpsEditor,
        help: ecoFpsHelp,
      ),
      RowDef(
        'Eco brightness',
        title: 'Brightness in Eco mode',
        look: RowLook.slider,
        needs: _battery,
        underSwitch: _ecoOn,
        help: ecoBrightnessHelp,
        editor: NumberEditor<Settings>(
          minimum: BatteryEcoSettings.minBrightnessPercent,
          maximum: BatteryEcoSettings.maxBrightnessPercent,
          step: 5,
          largeStep: 20,
          format: _ecoBrightnessLabel,
          read: (s) => s.eco.brightnessPercent,
          apply: (s, percent) =>
              s.copyWith(eco: s.eco.copyWith(brightnessPercent: percent)),
        ),
      ),
      const RowDef('Performance', title: '', isSectionHeading: true),
      const RowDef(
        'Performance profiles',
        title: 'Open performance & game profiles',
        icon: LucideIcons.gauge,
        action: SettingsRowAction.openGameConfig,
        navigates: true,
        description:
            'Manual TDP settings, GPU clock, OptiScaler, MAKO and per-game profiles',
      ),
    ],
  ),

  // --- Zone: System ----------------------------------------------------------
  CatDef(
    SettingsCategoryId.connections,
    'Connections',
    LucideIcons.wifi,
    subtitle:
        'Wi-Fi networks, band selection, access point pinning (BSSID), WireGuard and Bluetooth',
    [
      const RowDef(
        'Wireless',
        id: SettingsRowId.wireless,
        isSectionHeading: true,
      ),
      // The machine keeps these, not the configuration.
      const RowDef(
        'Wi-Fi',
        id: SettingsRowId.wifi,
        value: _unavailable,
        action: SettingsRowAction.toggleWifi,
        unavailable: _noWifiRadio,
      ),
      const RowDef(
        'Bluetooth',
        id: SettingsRowId.bluetooth,
        value: _unavailable,
        action: SettingsRowAction.toggleBluetooth,
        unavailable: _noBluetoothRadio,
        besidePrevious: true,
      ),
      const RowDef(
        'Airplane mode',
        id: SettingsRowId.airplane,
        action: SettingsRowAction.toggleAirplane,
        unavailable: _noRadio,
        besidePrevious: true,
      ),
      const RowDef(
        'Networks nearby',
        id: SettingsRowId.networksNearby,
        isSectionHeading: true,
        divided: false,
      ),
      const RowDef(
        'Refresh',
        id: SettingsRowId.refreshNetworks,
        action: SettingsRowAction.scanWifi,
        isCommand: true,
        unavailable: _noWifiScan,
      ),
      // Places taken by what is in range: see [HubSlot].
      const RowDef('Network in use', slot: HubSlot(HubList.networkInUse)),
      for (var i = 0; i < HubSlot.nearbyNetworks; i++)
        RowDef('Nearby network $i', slot: HubSlot(HubList.nearbyNetworks, i)),
      const RowDef(
        'WireGuard VPN',
        id: SettingsRowId.wireGuardVpn,
        isSectionHeading: true,
      ),
      const RowDef(
        'WireGuard',
        id: SettingsRowId.wireGuard,
        machine: MachineSetting.tunnel,
        machineEditor: TunnelEditor<SettingsView>(_tunnelsOf),
        unavailable: _noTunnel,
      ),
      const RowDef(
        'Import a .conf',
        id: SettingsRowId.importTunnel,
        icon: LucideIcons.upload,
        description: 'From local storage',
        action: SettingsRowAction.importTunnel,
        navigates: true,
        unavailable: _noWireGuard,
      ),
      const RowDef(
        'Import from phone',
        id: SettingsRowId.importTunnelFromPhone,
        icon: LucideIcons.qrCode,
        description: 'Local transfer via QR code',
        action: SettingsRowAction.importTunnelFromPhone,
        navigates: true,
        unavailable: _noWireGuard,
        besidePrevious: true,
      ),
      const RowDef(
        'Bluetooth peripherals',
        id: SettingsRowId.bluetoothPeripherals,
        isSectionHeading: true,
      ),
      for (var i = 0; i < HubSlot.bluetoothDevices; i++)
        RowDef(
          'Bluetooth device $i',
          slot: HubSlot(HubList.bluetoothDevices, i),
        ),
      // The whole lists: every network, pairing, forgetting.
      const RowDef(
        'Full lists',
        id: SettingsRowId.fullLists,
        isSectionHeading: true,
      ),
      const RowDef(
        'Wi-Fi networks',
        id: SettingsRowId.wifiNetworks,
        icon: LucideIcons.wifi,
        description: 'Every network in range, saved or not',
        value: wifiSummary,
        action: SettingsRowAction.openWifiNetworks,
        navigates: true,
      ),
      const RowDef(
        'Bluetooth devices',
        id: SettingsRowId.bluetoothDevices,
        icon: LucideIcons.bluetooth,
        description: 'Search, pair and forget a device',
        value: bluetoothSummary,
        action: SettingsRowAction.openBluetoothDevices,
        navigates: true,
      ),
      const RowDef(
        'WireGuard tunnels',
        id: SettingsRowId.wireGuardTunnels,
        icon: LucideIcons.keyRound,
        description: 'Add or remove a tunnel',
        value: wireGuardSummary,
        action: SettingsRowAction.openWireGuard,
        navigates: true,
      ),
    ],
  ),
  CatDef(
    SettingsCategoryId.system,
    'System',
    LucideIcons.cpu,
    subtitle:
        'Language, updates, service health, hardware info and Bazzite troubleshooting',
    label: 'System & device',
    [
      const RowDef('General and updates', isSectionHeading: true),
      RowDef(
        'Language',
        title: 'Interface language',
        editor: _languageEditor,
        look: RowLook.segments,
      ),
      RowDef(
        'Update channel',
        editor: _updateChannelEditor,
        look: RowLook.segments,
      ),
      const RowDef(
        'Software update',
        id: SettingsRowId.softwareUpdate,
        title: 'Search for updates',
        icon: LucideIcons.refreshCw,
        value: appUpdateSummary,
        action: SettingsRowAction.checkOrInstallUpdate,
        isCommand: true,
        description: 'GitHub Releases · Thomas-Sohier/launcher',
      ),
      const RowDef('Machine details', isSectionHeading: true),
      RowDef(
        'System information',
        id: SettingsRowId.systemInformation,
        value: systemInfoSummary,
        navigates: true,
        browsableSubPage: true,
        subRows: [
          RowDef(
            'Machine',
            figure: false,
            value: (v, s, strings) => _orUnknown(v.system.machine, strings),
          ),
          RowDef(
            'Operating system',
            figure: false,
            value: (v, s, strings) =>
                _orUnknown(v.system.operatingSystem, strings),
          ),
          RowDef(
            'Kernel',
            value: (v, s, strings) => _orUnknown(v.system.kernel, strings),
          ),
          RowDef(
            'Display',
            value: (v, s, strings) => switch (v.screenSize) {
              final size? => [
                strings.resolution(size),
                if (v.machine.refreshRate case final hz? when hz > 0) '$hz Hz',
              ].join(' · '),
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
          const RowDef('External storage', value: externalStorageSummary),
          RowDef(
            'IP address',
            value: (v, s, strings) => _orUnknown(v.address, strings),
          ),
          RowDef(
            'Uptime',
            value: (v, s, strings) => switch (v.system.uptime) {
              final up? => strings.uptime(up),
              null => strings.text('Unknown'),
            },
          ),
          RowDef('Launcher version', value: (v, s, strings) => kAppVersion),
        ],
      ),
      const RowDef('Services', isSectionHeading: true),
      const RowDef(
        'System health',
        id: SettingsRowId.systemHealth,
        action: SettingsRowAction.openSystemHealth,
        navigates: true,
      ),
      const RowDef('Diagnostics & rescue', isSectionHeading: true),
      const RowDef(
        'Restart the Wi-Fi',
        title: 'Restart Wi-Fi driver',
        icon: LucideIcons.wifi,
        action: SettingsRowAction.restartWifi,
        isCommand: true,
        description: 'Reloads the Wi-Fi card if no network responds',
      ),
      const RowDef(
        'Reset controller',
        title: 'Reset controller (InputPlumber)',
        icon: LucideIcons.gamepad2,
        action: SettingsRowAction.resetController,
        isCommand: true,
        description: 'Reconnects virtual controllers and restores profiles',
      ),
      const RowDef(
        'Force stop Steam',
        icon: LucideIcons.shieldAlert,
        action: SettingsRowAction.forceStopSteam,
        isCommand: true,
        description: 'Terminates a stuck Steam client in the background',
      ),
      const RowDef(
        'Export config backup',
        title: 'Export configuration backup',
        icon: LucideIcons.hardDriveDownload,
        action: SettingsRowAction.exportConfigBackup,
        isCommand: true,
        description:
            'Copies settings, per-game profiles and history to the backup folder of the launcher',
      ),
      const RowDef(
        'Logs',
        title: 'View system logs',
        icon: LucideIcons.download,
        action: SettingsRowAction.openLogs,
        navigates: true,
        description: 'Shows the latest events of the launcher',
      ),
      const RowDef('Reset', title: '', isSectionHeading: true),
      const RowDef(
        'Reset launcher settings',
        id: SettingsRowId.resetSettings,
        icon: LucideIcons.rotateCcw,
        action: SettingsRowAction.resetInterface,
        isCommand: true,
        description: 'Interface, home and sounds go back to their defaults',
      ),
    ],
  ),
];

/// A machine detail the backend could not read still has a row: an empty value
/// would read as a broken page rather than as a missing capability.
String _orUnknown(String? value, AppStrings strings) =>
    value ?? strings.text('Unknown');
