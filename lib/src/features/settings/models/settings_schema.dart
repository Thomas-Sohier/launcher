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
import 'package:switch_launcher/src/features/settings/models/machine_capabilities.dart';
import 'package:switch_launcher/src/features/settings/models/settings_row_action.dart';
import 'package:switch_launcher/src/features/settings/models/settings_view.dart';
import 'package:switch_launcher/src/features/update/models/app_update.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/editing/row_editor.dart';

typedef RowValue =
    String Function(SettingsView v, Settings s, AppStrings strings);

class RowDef {
  const RowDef(
    this.label, {
    this.value,
    this.action,
    this.editor,
    this.swatch,
    this.toggle,
    this.level,
    this.preview,
    this.isSectionHeading = false,
    this.navigates = false,
    this.isCommand = false,
    this.opensKeyboard = false,
    this.description,
    this.enabledWhen,
    this.needs,
    this.subRows = const [],
    this.browsableSubPage = false,
  });
  final String label;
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

  /// The row exists only on machines that pass this; null means all.
  final bool Function(MachineCapabilities machine)? needs;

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
  bool isEnabled(Settings settings) => enabledWhen?.call(settings) ?? true;

  /// Colour shown before the value (accent row).
  final Color Function(Settings settings)? swatch;

  /// An on/off setting, drawn as a switch: A flips it and saves at once.
  final RowToggle<Settings>? toggle;

  /// State of the row's switch; null shows its value instead.
  bool? switchState(SettingsView view, Settings settings) => switch (action) {
    // The machine keeps this one, not the configuration.
    SettingsRowAction.toggleChargeLimit => view.chargeLimit == ChargeLimit.on,
    SettingsRowAction.toggleWifi => view.radios.wifi,
    SettingsRowAction.toggleBluetooth => view.radios.bluetooth,
    _ => toggle?.read(settings),
  };

  /// 0..1 drawn as a level bar before the value (volume).
  final double Function(Settings settings)? level;

  /// Aspect ratio of the miniature tile drawn before the value (tile shape).
  final double? Function(Settings settings)? preview;

  /// Informational rows and section headings are skipped by controller focus.
  bool get isSelectable =>
      (action != null || editor != null || toggle != null || isSubMenu) &&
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
    this.title,
    this.icon,
    this.rows, {
    this.zone = 'System',
    this.browsable = false,
    this.listsApplications = false,
    this.embedsGameConfig = false,
  });

  /// Sidebar zone label (AppStrings key).
  final String zone;
  final String title;
  final IconData icon;
  final List<RowDef> rows;

  /// The content is the list of the added applications instead of [rows].
  final bool listsApplications;

  /// The content mounts the unified `GameConfigView(embedded: true)`.
  final bool embedsGameConfig;

  /// Read-only category: every row (but headings) takes the focus even
  /// without an action, so the controller can scroll a page longer than the
  /// screen. A on such a row only plays the boundary sound.
  final bool browsable;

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
  ]) => selectableRowIndexesIn(rows, settings, machine, browsable: browsable);
}

const settingsAccentChoices = <({String label, Color color})>[
  (label: 'Cyan Bazzite', color: Color(0xFF38BDF8)),
  (label: 'Glacier Blue', color: Color(0xFF60A5FA)),
  (label: 'Emerald', color: Color(0xFF34D399)),
  (label: 'Amber', color: Color(0xFFFBBF24)),
  (label: 'Coral', color: Color(0xFFFB7185)),
  (label: 'Deck Violet', color: Color(0xFFA78BFA)),
];

const settingsTileRatioChoices = <({String label, double ratio})>[
  (label: '16:9', ratio: 16 / 9),
  (label: '3:2', ratio: 3 / 2),
  (label: '4:3', ratio: 4 / 3),
  (label: 'Square', ratio: 1),
];

String percentLabel(int percent, AppStrings strings) => '$percent %';

String screenOffLabel(int minutes, AppStrings strings) =>
    minutes == 0 ? strings.text('Never') : '$minutes min';

String lowBatteryWarningLabel(int percent, AppStrings strings) =>
    percent == 0 ? strings.text('Off') : '$percent %';

String ecoFpsLabel(int fps, AppStrings strings) => '$fps FPS';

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
      ClockFormat.h24 => '24-hour',
      ClockFormat.h12 => '12-hour',
    });

const _languageLabels = {'auto': 'Automatic', 'fr': 'French', 'en': 'English'};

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
  options: _languageLabels.keys.toList(),
  isCurrent: (s, language) => s.language == language,
  apply: (s, language) => s.copyWith(language: language),
  optionLabel: (language, strings) => strings.text(_languageLabels[language]!),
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

final _ledModeEditor = ChoiceEditor<Settings, LedMode>(
  options: LedMode.values,
  isCurrent: (s, mode) => s.ledMode == mode,
  apply: (s, mode) => s.copyWith(ledMode: mode),
  optionLabel: (mode, strings) => switch (mode) {
    LedMode.off => strings.text('Off'),
    LedMode.accent => strings.text('Accent colour'),
    LedMode.white => strings.text('White'),
  },
);

final _rumbleIntensityEditor = ChoiceEditor<Settings, RumbleIntensity>(
  options: RumbleIntensity.values,
  isCurrent: (s, intensity) => s.rumbleIntensity == intensity,
  apply: (s, intensity) => s.copyWith(rumbleIntensity: intensity),
  optionLabel: (intensity, strings) => switch (intensity) {
    RumbleIntensity.off => strings.text('Off'),
    RumbleIntensity.low => strings.text('Low'),
    RumbleIntensity.medium => strings.text('Medium'),
    RumbleIntensity.high => strings.text('High'),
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

final _targetGamepadEditor = ChoiceEditor<Settings, GamepadTarget>(
  options: GamepadTarget.values,
  isCurrent: (s, target) => s.targetGamepad == target,
  apply: (s, target) => s.copyWith(targetGamepad: target),
  optionLabel: (target, strings) => switch (target) {
    GamepadTarget.xb360 => 'Xbox 360',
    GamepadTarget.ds5 => 'DualSense',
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

String statusBarSummary(SettingsView v, Settings s, AppStrings strings) {
  final count = [
    s.statusBar.showDate,
    s.statusBar.showNetwork,
    s.statusBar.showBattery,
    s.statusBar.showControllerBattery,
  ].where((shown) => shown).length;
  return strings.statusBarSummary(
    showClock: s.statusBar.showClock,
    h24: s.statusBar.clockFormat == ClockFormat.h24,
    itemCount: count,
  );
}

String automaticSourcesSummary(SettingsView v, Settings s, AppStrings strings) {
  final count = [
    s.sources.steam,
    s.sources.flatpak,
    s.sources.desktop,
    s.sources.emulation,
  ].where((enabled) => enabled).length;
  return strings.activeSourceCount(count);
}

String autoEcoSummary(SettingsView v, Settings s, AppStrings strings) =>
    s.eco.enabled
    ? '≤ ${s.eco.thresholdPercent} % · ${s.eco.tdpWatts} W · ${s.eco.fpsLimit} FPS'
    : strings.text('Off');

String acBatterySummary(SettingsView v, Settings s, AppStrings strings) =>
    s.powerProfile.enabled
    ? '${s.powerProfile.acTdpWatts} W/${s.powerProfile.acRefreshRate} Hz · ${s.powerProfile.batteryTdpWatts} W/${s.powerProfile.batteryRefreshRate} Hz'
    : strings.text('Off');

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

String _unavailable(SettingsView v, Settings s, AppStrings strings) =>
    strings.text('Unavailable');

bool _blanking(MachineCapabilities m) => m.screenBlanking;
bool _blankingOnBattery(MachineCapabilities m) =>
    m.screenBlanking && m.hasBattery;
bool _chargeLimit(MachineCapabilities m) => m.chargeLimit;
bool _battery(MachineCapabilities m) => m.hasBattery;
bool _guideLearning(MachineCapabilities m) => m.canLearnGuide;
bool _rumble(MachineCapabilities m) => m.rumbleControl;
bool _leds(MachineCapabilities m) => m.ledControl;
bool _controllerProfile(MachineCapabilities m) => m.hasControllerProfile;
bool _desktopMode(MachineCapabilities m) => m.hasDesktopMode;

final List<CatDef> kSettingsSchema = [
  // --- Zone: Interface -------------------------------------------------------
  CatDef('Profile', Icons.account_circle_outlined, zone: 'Interface', [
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
    const RowDef('Activity', isSectionHeading: true),
    const RowDef(
      'Activity statistics',
      value: activityStatsSummary,
      action: SettingsRowAction.openActivityStats,
      navigates: true,
    ),
  ]),
  CatDef('Appearance', Icons.palette_outlined, zone: 'Interface', [
    const RowDef('Theme & readability', isSectionHeading: true),
    RowDef('Accent colour', editor: _accentEditor, swatch: (s) => s.accent),
    RowDef(
      'Interface size',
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
      'Animations',
      toggle: RowToggle(
        read: (s) => s.animations,
        apply: (s, {required on}) => s.copyWith(animations: on),
      ),
    ),
    RowDef(
      'Complete quick menu',
      toggle: RowToggle(
        read: (s) => s.quickMenuComplete,
        apply: (s, {required on}) => s.copyWith(quickMenuComplete: on),
      ),
      description: 'Show all expert controls by default in the quick menu',
    ),
  ]),
  CatDef('Home', Icons.home_outlined, zone: 'Interface', [
    const RowDef('Layout', isSectionHeading: true),
    RowDef(
      'Folder organisation',
      editor: _folderSourcesEditor,
      description: 'Sources shown as a folder tile on the home screen',
    ),
    RowDef(
      'Tile order',
      editor: _homeOrderEditor,
      description: 'Last launched first, or the order of the configuration',
    ),
    RowDef(
      'Tile shape',
      editor: _tileRatioEditor,
      preview: (s) => s.home.tileAspectRatio,
    ),
    RowDef(
      'Home filters',
      toggle: RowToggle(
        read: (s) => s.home.filters,
        apply: (s, {required on}) =>
            s.copyWith(home: s.home.copyWith(filters: on)),
      ),
      description: 'Switch between source rows on the home screen with L and R',
    ),
    const RowDef('Grid density', isSectionHeading: true),
    RowDef(
      'Tiles per row',
      editor: NumberEditor<Settings>(
        minimum: HomeSettings.minRowLimit,
        maximum: HomeSettings.maxRowLimit,
        read: (s) => s.home.rowLimit,
        apply: (s, limit) => s.copyWith(home: s.home.copyWith(rowLimit: limit)),
      ),
    ),
    RowDef(
      'Grid columns',
      description: 'Tiles per row in a folder and in All software',
      editor: NumberEditor<Settings>(
        minimum: HomeSettings.minGridColumns,
        maximum: HomeSettings.maxGridColumns,
        read: (s) => s.home.gridColumns,
        apply: (s, columns) =>
            s.copyWith(home: s.home.copyWith(gridColumns: columns)),
      ),
    ),
    const RowDef('Screen elements', isSectionHeading: true),
    RowDef(
      'Status bar',
      value: statusBarSummary,
      navigates: true,
      subRows: [
        RowDef('Clock', editor: _clockEditor),
        RowDef(
          'Date',
          toggle: RowToggle(
            read: (s) => s.statusBar.showDate,
            apply: (s, {required on}) =>
                s.copyWith(statusBar: s.statusBar.copyWith(showDate: on)),
          ),
        ),
        RowDef(
          'Network',
          toggle: RowToggle(
            read: (s) => s.statusBar.showNetwork,
            apply: (s, {required on}) =>
                s.copyWith(statusBar: s.statusBar.copyWith(showNetwork: on)),
          ),
        ),
        RowDef(
          'Battery',
          toggle: RowToggle(
            read: (s) => s.statusBar.showBattery,
            apply: (s, {required on}) =>
                s.copyWith(statusBar: s.statusBar.copyWith(showBattery: on)),
          ),
        ),
        RowDef(
          'Controller battery',
          toggle: RowToggle(
            read: (s) => s.statusBar.showControllerBattery,
            apply: (s, {required on}) => s.copyWith(
              statusBar: s.statusBar.copyWith(showControllerBattery: on),
            ),
          ),
        ),
      ],
    ),
    RowDef(
      'Desktop button',
      toggle: RowToggle(
        read: (s) => s.home.showDesktopButton,
        apply: (s, {required on}) =>
            s.copyWith(home: s.home.copyWith(showDesktopButton: on)),
      ),
      needs: _desktopMode,
    ),
  ]),
  CatDef('Audio', Icons.volume_up_outlined, zone: 'Interface', [
    const RowDef('Interface', isSectionHeading: true),
    RowDef(
      'Sound effects',
      toggle: RowToggle(
        read: (s) => s.sound.effects,
        apply: (s, {required on}) =>
            s.copyWith(sound: s.sound.copyWith(effects: on)),
      ),
    ),
    RowDef(
      'Effect volume',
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
      level: (s) => s.sound.volume,
      enabledWhen: (s) => s.sound.effects,
    ),
  ]),

  // --- Zone: Games & apps ----------------------------------------------------
  const CatDef(
    'Performance & game profiles',
    Icons.speed_rounded,
    [],
    zone: 'Games & apps',
    embedsGameConfig: true,
  ),
  CatDef('Library', Icons.videogame_asset_outlined, zone: 'Games & apps', [
    const RowDef('Sources', isSectionHeading: true),
    RowDef(
      'Automatic sources',
      value: automaticSourcesSummary,
      navigates: true,
      subRows: [
        RowDef(
          'Steam games',
          toggle: RowToggle(
            read: (s) => s.sources.steam,
            apply: (s, {required on}) =>
                s.copyWith(sources: s.sources.copyWith(steam: on)),
          ),
        ),
        RowDef(
          'Close Steam after the game',
          toggle: RowToggle(
            read: (s) => s.sources.closeSteamAfterGame,
            apply: (s, {required on}) => s.copyWith(
              sources: s.sources.copyWith(closeSteamAfterGame: on),
            ),
          ),
          enabledWhen: (s) => s.sources.steam,
        ),
        RowDef(
          'Flatpak applications',
          toggle: RowToggle(
            read: (s) => s.sources.flatpak,
            apply: (s, {required on}) =>
                s.copyWith(sources: s.sources.copyWith(flatpak: on)),
          ),
        ),
        RowDef(
          'Desktop entries',
          toggle: RowToggle(
            read: (s) => s.sources.desktop,
            apply: (s, {required on}) =>
                s.copyWith(sources: s.sources.copyWith(desktop: on)),
          ),
        ),
        RowDef(
          'Emulation',
          toggle: RowToggle(
            read: (s) => s.sources.emulation,
            apply: (s, {required on}) =>
                s.copyWith(sources: s.sources.copyWith(emulation: on)),
          ),
        ),
      ],
    ),
    RowDef(
      'Refresh applications',
      value: (v, s, strings) => strings.text('Refresh now'),
      action: SettingsRowAction.refreshAppSources,
      isCommand: true,
    ),
    const RowDef('Local folders', isSectionHeading: true),
    RowDef(
      'Game folders',
      value: (v, s, strings) =>
          strings.folderCount(s.sources.gameFolders.length),
      action: SettingsRowAction.manageGameFolders,
      navigates: true,
    ),
    RowDef('Detected games', value: (v, s, strings) => v.detectedGames),
    RowDef(
      'Windows games (.exe)',
      value: (v, s, strings) => strings.text(v.windowsGames),
    ),
    RowDef(
      'Scan folders again',
      value: (v, s, strings) => strings.text('Scan now'),
      action: SettingsRowAction.rescanGameFolders,
      isCommand: true,
    ),
    const RowDef('Launch & performance', isSectionHeading: true),
    RowDef(
      'Game configuration',
      value: (v, s, strings) => strings.text('Global defaults'),
      action: SettingsRowAction.openGameConfig,
      navigates: true,
      description: 'CPU affinity, TDP, display, FSR 4, MAKO and overlay',
    ),
  ]),
  const CatDef(
    'Applications',
    Icons.apps_rounded,
    [],
    zone: 'Games & apps',
    listsApplications: true,
  ),

  // --- Zone: Hardware & power ------------------------------------------------
  CatDef('Controllers', Icons.sports_esports, zone: 'Hardware & power', [
    const RowDef('Devices', isSectionHeading: true),
    RowDef(
      'Connected controllers',
      value: (v, s, strings) => strings.connectedControllers(v.gamepadCount),
      action: SettingsRowAction.openControllers,
      navigates: true,
    ),
    RowDef(
      'Guide button',
      value: (v, s, strings) => v.guideBinding.describe(),
      action: SettingsRowAction.reassignGuide,
      needs: _guideLearning,
    ),
    RowDef(
      'Virtual controller',
      editor: _targetGamepadEditor,
      needs: _controllerProfile,
      description: 'DualSense enables native gyro and touchpad where supported',
    ),
    const RowDef('Feedback & lighting', isSectionHeading: true),
    RowDef('Vibration', editor: _rumbleIntensityEditor, needs: _rumble),
    RowDef('Joystick LEDs', editor: _ledModeEditor, needs: _leds),
  ]),
  CatDef('Power & display', Icons.bolt_outlined, zone: 'Hardware & power', [
    const RowDef('Sleep', isSectionHeading: true),
    RowDef(
      'Screen off',
      editor: _screenOffEditor,
      needs: _blanking,
      description: 'Idle time on the home screen; the machine stays awake',
    ),
    RowDef(
      'Auto sleep',
      editor: _autoSleepEditor,
      needs: _blankingOnBattery,
      description: 'After screen off on battery',
    ),
    RowDef(
      'Smart dock mode',
      toggle: RowToggle(
        read: (s) => s.energy.smartDock,
        apply: (s, {required on}) =>
            s.copyWith(energy: s.energy.copyWith(smartDock: on)),
      ),
      needs: _blanking,
      description:
          'Blanks internal screen and routes audio to HDMI on external display',
    ),
    const RowDef('Battery', isSectionHeading: true),
    const RowDef(
      'Charge limit',
      action: SettingsRowAction.toggleChargeLimit,
      needs: _chargeLimit,
      description: 'Stops before 100 % to spare the battery',
    ),
    RowDef(
      'Low battery warning',
      editor: _lowBatteryWarningEditor,
      needs: _battery,
    ),
    RowDef(
      'Controller low battery warning',
      editor: _lowControllerBatteryWarningEditor,
    ),
    RowDef(
      'Auto eco mode',
      value: autoEcoSummary,
      navigates: true,
      needs: _battery,
      description: 'Caps power and frame rate when battery gets low',
      subRows: [
        RowDef(
          'Auto eco mode',
          toggle: RowToggle(
            read: (s) => s.eco.enabled,
            apply: (s, {required on}) =>
                s.copyWith(eco: s.eco.copyWith(enabled: on)),
          ),
          needs: _battery,
          description: 'Caps power and frame rate when battery gets low',
        ),
        RowDef(
          'Eco threshold',
          needs: _battery,
          enabledWhen: (s) => s.eco.enabled,
          editor: NumberEditor<Settings>(
            minimum: BatteryEcoSettings.minThresholdPercent,
            maximum: BatteryEcoSettings.maxThresholdPercent,
            step: 5,
            format: percentLabel,
            read: (s) => s.eco.thresholdPercent,
            apply: (s, percent) =>
                s.copyWith(eco: s.eco.copyWith(thresholdPercent: percent)),
          ),
        ),
        RowDef(
          'Eco TDP',
          needs: _battery,
          enabledWhen: (s) => s.eco.enabled,
          editor: NumberEditor<Settings>(
            minimum: BatteryEcoSettings.minTdpWatts,
            maximum: BatteryEcoSettings.maxTdpWatts,
            format: ecoTdpLabel,
            read: (s) => s.eco.tdpWatts,
            apply: (s, watts) =>
                s.copyWith(eco: s.eco.copyWith(tdpWatts: watts)),
          ),
        ),
        RowDef(
          'Eco FPS limit',
          needs: _battery,
          enabledWhen: (s) => s.eco.enabled,
          editor: _ecoFpsEditor,
        ),
      ],
    ),
    RowDef(
      'AC / Battery profile',
      value: acBatterySummary,
      navigates: true,
      needs: _battery,
      description: 'Switches TDP and refresh rate when plugged or unplugged',
      subRows: [
        RowDef(
          'AC / Battery profile',
          toggle: RowToggle(
            read: (s) => s.powerProfile.enabled,
            apply: (s, {required on}) =>
                s.copyWith(powerProfile: s.powerProfile.copyWith(enabled: on)),
          ),
          needs: _battery,
          description:
              'Switches TDP and refresh rate when plugged or unplugged',
        ),
        RowDef(
          'AC TDP',
          needs: _battery,
          enabledWhen: (s) => s.powerProfile.enabled,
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
          needs: _battery,
          enabledWhen: (s) => s.powerProfile.enabled,
          editor: _acRefreshEditor,
        ),
        RowDef(
          'Battery TDP',
          needs: _battery,
          description: 'Upper limit: a game set lower keeps its own value',
          enabledWhen: (s) => s.powerProfile.enabled,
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
          needs: _battery,
          description: 'Upper limit: a game set lower keeps its own value',
          enabledWhen: (s) => s.powerProfile.enabled,
          editor: _batteryRefreshEditor,
        ),
      ],
    ),
  ]),

  // --- Zone: System ----------------------------------------------------------
  const CatDef('Connections', Icons.wifi_rounded, [
    RowDef('Wireless', isSectionHeading: true),
    // The machine keeps these, not the configuration. The value only shows
    // without a radio to switch.
    RowDef('Wi-Fi', value: _unavailable, action: SettingsRowAction.toggleWifi),
    RowDef(
      'Wi-Fi networks',
      value: wifiSummary,
      action: SettingsRowAction.openWifiNetworks,
      navigates: true,
    ),
    RowDef(
      'Bluetooth',
      value: _unavailable,
      action: SettingsRowAction.toggleBluetooth,
    ),
    RowDef(
      'Bluetooth devices',
      value: bluetoothSummary,
      action: SettingsRowAction.openBluetoothDevices,
      navigates: true,
    ),
    RowDef('VPN', isSectionHeading: true),
    RowDef(
      'WireGuard',
      value: wireGuardSummary,
      action: SettingsRowAction.openWireGuard,
      navigates: true,
    ),
  ]),
  CatDef('System', Icons.settings_outlined, [
    const RowDef('General', isSectionHeading: true),
    RowDef('Language', editor: _languageEditor),
    const RowDef('Device', isSectionHeading: true),
    RowDef('Version', value: (v, s, strings) => kAppVersion),
    const RowDef(
      'Software update',
      value: appUpdateSummary,
      action: SettingsRowAction.checkOrInstallUpdate,
      isCommand: true,
      description: 'Check and install updates from GitHub Releases',
    ),
    RowDef('Update channel', editor: _updateChannelEditor),
    RowDef(
      'System information',
      value: systemInfoSummary,
      navigates: true,
      browsableSubPage: true,
      subRows: [
        RowDef(
          'Machine',
          value: (v, s, strings) => _orUnknown(v.system.machine, strings),
        ),
        RowDef(
          'Operating system',
          value: (v, s, strings) =>
              _orUnknown(v.system.operatingSystem, strings),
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
        const RowDef('External storage', value: externalStorageSummary),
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
      ],
    ),
    const RowDef('Diagnostics & rescue', isSectionHeading: true),
    const RowDef('Logs', action: SettingsRowAction.openLogs, navigates: true),
    const RowDef(
      'System health',
      action: SettingsRowAction.openSystemHealth,
      navigates: true,
    ),
    const RowDef(
      'Reset controller',
      action: SettingsRowAction.resetController,
      isCommand: true,
      description: 'Reconnects InputPlumber and restores controller profiles',
    ),
    const RowDef(
      'Restart the Wi-Fi',
      action: SettingsRowAction.restartWifi,
      isCommand: true,
      description: 'Reloads the driver when no network answers any more',
    ),
    const RowDef(
      'Force stop Steam',
      action: SettingsRowAction.forceStopSteam,
      isCommand: true,
      description: 'Stops a stuck background Steam client',
    ),
    const RowDef(
      'Export config backup',
      action: SettingsRowAction.exportConfigBackup,
      isCommand: true,
      description:
          'Copies settings, profiles and play history to a backup folder',
    ),
  ]),
];

/// A machine detail the backend could not read still has a row: an empty value
/// would read as a broken page rather than as a missing capability.
String _orUnknown(String? value, AppStrings strings) =>
    value ?? strings.text('Unknown');
