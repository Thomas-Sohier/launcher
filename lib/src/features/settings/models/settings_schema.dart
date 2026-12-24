import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/app_version.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/battery/models/charge_limit.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/models/library_filter.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/profile/models/profile_avatar.dart';
import 'package:switch_launcher/src/features/settings/models/settings_row_action.dart';
import 'package:switch_launcher/src/features/settings/models/settings_view.dart';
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
    this.needsScreenBlanking = false,
    this.needsChargeLimit = false,
    this.needsBattery = false,
    this.needsGuideLearning = false,
    this.needsLedControl = false,
    this.needsRumbleControl = false,
    this.system,
    this.option,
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

  /// Shown only where the launcher blanks the screen itself.
  final bool needsScreenBlanking;

  /// Shown only where the battery's charge can be limited.
  final bool needsChargeLimit;

  /// Shown only on machines with a battery.
  final bool needsBattery;

  /// Shown only where the input backend can learn a Guide button binding.
  final bool needsGuideLearning;

  /// Shown only where joystick ring LEDs are supported.
  final bool needsLedControl;

  /// Shown only where controller rumble intensity is supported.
  final bool needsRumbleControl;

  /// The graphics enhancement the row is about. Alone, the row explains it.
  final Enhancement? system;

  /// The option of [system] the row sets. It can go to the quick menu.
  final EnhancementOption? option;

  /// Nested rows opened in a declarative sub-menu when this row is activated.
  final List<RowDef> subRows;

  /// When [subRows] is non-empty, marks the sub-menu as read-only browsable
  /// (every non-heading row takes focus so the controller can scroll it).
  final bool browsableSubPage;

  /// Whether activating this row opens a declarative nested sub-menu.
  bool get isSubMenu => subRows.isNotEmpty;

  /// The row only explains, [missing] what it needs or not setting anything: A
  /// opens its help.
  bool opensHelp(EnhancementGaps missing) =>
      system != null && (option?.isMissing(missing) ?? true);

  /// [missing]: the enhancements this machine lacks.
  bool isShown({
    required bool screenBlanking,
    bool chargeLimit = false,
    bool hasBattery = false,
    bool canLearnGuide = true,
    bool ledControl = false,
    bool rumbleControl = false,
    EnhancementGaps missing = const {},
  }) =>
      (screenBlanking || !needsScreenBlanking) &&
      (chargeLimit || !needsChargeLimit) &&
      (hasBattery || !needsBattery) &&
      (canLearnGuide || !needsGuideLearning) &&
      (ledControl || !needsLedControl) &&
      (rumbleControl || !needsRumbleControl) &&
      (option == null || !missing.containsKey(system!.id));

  /// Whether the row is active under [settings].
  bool isEnabled(Settings settings) => enabledWhen?.call(settings) ?? true;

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
      (action != null || editor != null || system != null || isSubMenu) &&
      !isSectionHeading;

  /// Indexes of [subRows] that can take controller focus under [settings].
  List<int> selectableSubRowIndexesFor(
    Settings settings, {
    bool screenBlanking = false,
    bool chargeLimit = false,
    bool hasBattery = false,
    bool canLearnGuide = true,
    bool ledControl = false,
    bool rumbleControl = false,
    EnhancementGaps missing = const {},
  }) => selectableRowIndexesIn(
    subRows,
    settings,
    browsable: browsableSubPage,
    screenBlanking: screenBlanking,
    chargeLimit: chargeLimit,
    hasBattery: hasBattery,
    canLearnGuide: canLearnGuide,
    ledControl: ledControl,
    rumbleControl: rumbleControl,
    missing: missing,
  );
}

/// Whether row [index] in [rows] should be rendered under these capabilities.
/// A section heading is shown only when at least one non-heading row before
/// the next heading is shown.
bool isRowVisibleInList(
  List<RowDef> rows,
  int index, {
  required bool screenBlanking,
  bool chargeLimit = false,
  bool hasBattery = false,
  bool canLearnGuide = true,
  bool ledControl = false,
  bool rumbleControl = false,
  EnhancementGaps missing = const {},
}) {
  final row = rows[index];
  if (row.isSectionHeading) {
    for (var i = index + 1; i < rows.length; i++) {
      if (rows[i].isSectionHeading) break;
      if (rows[i].isShown(
        screenBlanking: screenBlanking,
        chargeLimit: chargeLimit,
        hasBattery: hasBattery,
        canLearnGuide: canLearnGuide,
        ledControl: ledControl,
        rumbleControl: rumbleControl,
        missing: missing,
      )) {
        return true;
      }
    }
    return false;
  }
  return row.isShown(
    screenBlanking: screenBlanking,
    chargeLimit: chargeLimit,
    hasBattery: hasBattery,
    canLearnGuide: canLearnGuide,
    ledControl: ledControl,
    rumbleControl: rumbleControl,
    missing: missing,
  );
}

/// Indexes of [rows] that can take controller focus under [settings] and the
/// machine capabilities.
List<int> selectableRowIndexesIn(
  List<RowDef> rows,
  Settings settings, {
  bool browsable = false,
  bool screenBlanking = false,
  bool chargeLimit = false,
  bool hasBattery = false,
  bool canLearnGuide = true,
  bool ledControl = false,
  bool rumbleControl = false,
  EnhancementGaps missing = const {},
}) => [
  for (var i = 0; i < rows.length; i++)
    if ((rows[i].isSelectable || (browsable && !rows[i].isSectionHeading)) &&
        rows[i].isEnabled(settings) &&
        rows[i].isShown(
          screenBlanking: screenBlanking,
          chargeLimit: chargeLimit,
          hasBattery: hasBattery,
          canLearnGuide: canLearnGuide,
          ledControl: ledControl,
          rumbleControl: rumbleControl,
          missing: missing,
        ))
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
  });

  /// Sidebar zone label (AppStrings key).
  final String zone;
  final String title;
  final IconData icon;
  final List<RowDef> rows;

  /// The content is the list of the added applications instead of [rows].
  final bool listsApplications;

  /// Read-only category: every row (but headings) takes the focus even
  /// without an action, so the controller can scroll a page longer than the
  /// screen. A on such a row only plays the boundary sound.
  final bool browsable;

  /// Whether at least one row of this category is shown on this machine.
  bool isShown({
    bool screenBlanking = false,
    bool chargeLimit = false,
    bool hasBattery = false,
    bool canLearnGuide = true,
    bool ledControl = false,
    bool rumbleControl = false,
    EnhancementGaps missing = const {},
  }) =>
      listsApplications ||
      rows.any(
        (row) =>
            !row.isSectionHeading &&
            row.isShown(
              screenBlanking: screenBlanking,
              chargeLimit: chargeLimit,
              hasBattery: hasBattery,
              canLearnGuide: canLearnGuide,
              ledControl: ledControl,
              rumbleControl: rumbleControl,
              missing: missing,
            ),
      );

  List<int> get selectableRowIndexes => [
    for (var i = 0; i < rows.length; i++)
      if (rows[i].isSelectable || (browsable && !rows[i].isSectionHeading)) i,
  ];

  /// [selectableRowIndexes] without the rows that are inactive under
  /// [settings] (`enabledWhen`) or hidden on this machine: the focus skips them.
  List<int> selectableRowIndexesFor(
    Settings settings, {
    bool screenBlanking = false,
    bool chargeLimit = false,
    bool hasBattery = false,
    bool canLearnGuide = true,
    bool ledControl = false,
    bool rumbleControl = false,
    EnhancementGaps missing = const {},
  }) => selectableRowIndexesIn(
    rows,
    settings,
    browsable: browsable,
    screenBlanking: screenBlanking,
    chargeLimit: chargeLimit,
    hasBattery: hasBattery,
    canLearnGuide: canLearnGuide,
    ledControl: ledControl,
    rumbleControl: rumbleControl,
    missing: missing,
  );
}

const settingsAccentChoices = <({String label, Color color})>[
  (label: 'Cyan', color: Color(0xFF00E5FF)),
  (label: 'Blue', color: Color(0xFF448AFF)),
  (label: 'Purple', color: Color(0xFFB06CFF)),
  (label: 'Green', color: Color(0xFF35D49A)),
  (label: 'Orange', color: Color(0xFFFF7849)),
  (label: 'Red', color: Color(0xFFFF4D67)),
  (label: 'White', color: Color(0xFFF5F5F5)),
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
  isCurrent: (s, avatar) => parseProfileAvatar(s.avatar) == avatar,
  apply: (s, avatar) => s.copyWith(
    avatar: encodeProfileAvatar(avatar),
    clearAvatar: avatar is AutomaticAvatar,
  ),
  optionLabel: profileAvatarLabel,
  customLabel: (s, strings) =>
      profileAvatarLabel(parseProfileAvatar(s.avatar), strings),
);

final _languageEditor = ChoiceEditor<Settings, String>(
  options: _languageLabels.keys.toList(),
  isCurrent: (s, language) => s.language == language,
  apply: (s, language) => s.copyWith(language: language),
  optionLabel: (language, strings) => strings.text(_languageLabels[language]!),
);

final _accentEditor = ChoiceEditor<Settings, ({String label, Color color})>(
  options: settingsAccentChoices,
  isCurrent: (s, choice) => s.accent == choice.color,
  apply: (s, choice) => s.copyWith(accent: choice.color),
  optionLabel: (choice, strings) => strings.text(choice.label),
);

final _tileRatioEditor = ChoiceEditor<Settings, ({String label, double ratio})>(
  options: settingsTileRatioChoices,
  isCurrent: (s, choice) => (choice.ratio - s.tileAspectRatio).abs() < .01,
  apply: (s, choice) => s.copyWith(tileAspectRatio: choice.ratio),
  optionLabel: (choice, strings) => strings.text(choice.label),
);

final _screenOffEditor = ChoiceEditor<Settings, int>(
  options: Settings.screenOffChoices,
  isCurrent: (s, minutes) => s.screenOffMinutes == minutes,
  apply: (s, minutes) => s.copyWith(screenOffMinutes: minutes),
  optionLabel: screenOffLabel,
  customLabel: (s, strings) => screenOffLabel(s.screenOffMinutes, strings),
);

final _autoSleepEditor = ChoiceEditor<Settings, int>(
  options: Settings.autoSleepChoices,
  isCurrent: (s, minutes) => s.autoSleepMinutes == minutes,
  apply: (s, minutes) => s.copyWith(autoSleepMinutes: minutes),
  optionLabel: screenOffLabel,
  customLabel: (s, strings) => screenOffLabel(s.autoSleepMinutes, strings),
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
  options: Settings.lowBatteryWarningChoices,
  isCurrent: (s, percent) => s.lowBatteryWarningPercent == percent,
  apply: (s, percent) => s.copyWith(lowBatteryWarningPercent: percent),
  optionLabel: lowBatteryWarningLabel,
  customLabel: (s, strings) =>
      lowBatteryWarningLabel(s.lowBatteryWarningPercent, strings),
);

final _lowControllerBatteryWarningEditor = ChoiceEditor<Settings, int>(
  options: Settings.lowBatteryWarningChoices,
  isCurrent: (s, percent) => s.lowControllerBatteryWarningPercent == percent,
  apply: (s, percent) =>
      s.copyWith(lowControllerBatteryWarningPercent: percent),
  optionLabel: lowBatteryWarningLabel,
  customLabel: (s, strings) =>
      lowBatteryWarningLabel(s.lowControllerBatteryWarningPercent, strings),
);

final _ecoFpsEditor = ChoiceEditor<Settings, int>(
  options: Settings.batteryEcoFpsChoices,
  isCurrent: (s, fps) => s.batteryEcoFpsLimit == fps,
  apply: (s, fps) => s.copyWith(batteryEcoFpsLimit: fps),
  optionLabel: ecoFpsLabel,
  customLabel: (s, strings) => ecoFpsLabel(s.batteryEcoFpsLimit, strings),
);

String _refreshLabel(int hz, AppStrings strings) => '$hz Hz';

final _acRefreshEditor = ChoiceEditor<Settings, int>(
  options: Settings.powerSourceRefreshChoices,
  isCurrent: (s, hz) => s.acRefreshRate == hz,
  apply: (s, hz) => s.copyWith(acRefreshRate: hz),
  optionLabel: _refreshLabel,
  customLabel: (s, strings) => _refreshLabel(s.acRefreshRate, strings),
);

final _batteryRefreshEditor = ChoiceEditor<Settings, int>(
  options: Settings.powerSourceRefreshChoices,
  isCurrent: (s, hz) => s.batteryRefreshRate == hz,
  apply: (s, hz) => s.copyWith(batteryRefreshRate: hz),
  optionLabel: _refreshLabel,
  customLabel: (s, strings) => _refreshLabel(s.batteryRefreshRate, strings),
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
      CatalogOrganizer.grouped(s.folderSources).length ==
      (all ? LibraryFilter.folders.length : 0),
  apply: (s, all) => s.copyWith(
    folderSources: {
      ...s.folderSources.where((name) => !CatalogOrganizer.isKnown(name)),
      if (all) ...LibraryFilter.folders.map((category) => category.name),
    },
  ),
  optionLabel: (all, strings) => strings.text(all ? 'All sources' : 'None'),
  customLabel: (s, strings) => folderSourcesLabel(s.folderSources, strings),
);

final _homeOrderEditor = ChoiceEditor<Settings, HomeOrder>(
  options: HomeOrder.values,
  isCurrent: (s, order) => s.homeOrder == order,
  apply: (s, order) => s.copyWith(homeOrder: order),
  optionLabel: homeOrderLabel,
);

final _clockEditor = ChoiceEditor<Settings, ClockFormat?>(
  options: _clockChoices,
  isCurrent: (s, format) =>
      format == null ? !s.showClock : s.showClock && s.clockFormat == format,
  apply: (s, format) => format == null
      ? s.copyWith(showClock: false)
      : s.copyWith(showClock: true, clockFormat: format),
  optionLabel: _clockChoiceLabel,
);

String statusBarSummary(SettingsView v, Settings s, AppStrings strings) {
  final count = [
    s.showDate,
    s.showNetwork,
    s.showBattery,
    s.showControllerBattery,
  ].where((shown) => shown).length;
  return strings.statusBarSummary(
    showClock: s.showClock,
    h24: s.clockFormat == ClockFormat.h24,
    itemCount: count,
  );
}

String automaticSourcesSummary(SettingsView v, Settings s, AppStrings strings) {
  final count = [
    s.steamSource,
    s.flatpakSource,
    s.desktopSource,
    s.emulationSource,
  ].where((enabled) => enabled).length;
  return strings.activeSourceCount(count);
}

String autoEcoSummary(SettingsView v, Settings s, AppStrings strings) =>
    s.batteryEcoEnabled
    ? '≤ ${s.batteryEcoThresholdPercent} % · ${s.batteryEcoTdpWatts} W · ${s.batteryEcoFpsLimit} FPS'
    : strings.text('Off');

String acBatterySummary(SettingsView v, Settings s, AppStrings strings) =>
    s.acBatteryProfileEnabled
    ? '${s.acTdpWatts} W/${s.acRefreshRate} Hz · ${s.batteryTdpWatts} W/${s.batteryRefreshRate} Hz'
    : strings.text('Off');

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

final List<CatDef> kSettingsSchema = [
  // --- Zone: Interface -------------------------------------------------------
  CatDef('Profile', Icons.account_circle_outlined, zone: 'Interface', [
    const RowDef('Identity', isSectionHeading: true),
    RowDef(
      'Name',
      value: (v, s, strings) =>
          s.userName.trim().isEmpty ? strings.text('Not set') : s.userName,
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
      action: SettingsRowAction.toggleAnimations,
      toggle: (v, s) => s.animations,
    ),
    RowDef(
      'Complete quick menu',
      action: SettingsRowAction.toggleQuickMenuComplete,
      toggle: (v, s) => s.quickMenuComplete,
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
      preview: (s) => s.tileAspectRatio,
    ),
    RowDef(
      'Home filters',
      action: SettingsRowAction.toggleHomeFilters,
      toggle: (v, s) => s.homeFilters,
      description: 'Switch between source rows on the home screen with L and R',
    ),
    const RowDef('Grid density', isSectionHeading: true),
    RowDef(
      'Tiles per row',
      editor: NumberEditor<Settings>(
        minimum: Settings.minHomeRowLimit,
        maximum: Settings.maxHomeRowLimit,
        read: (s) => s.homeRowLimit,
        apply: (s, limit) => s.copyWith(homeRowLimit: limit),
      ),
    ),
    RowDef(
      'Grid columns',
      description: 'Tiles per row in a folder and in All software',
      editor: NumberEditor<Settings>(
        minimum: Settings.minGridColumns,
        maximum: Settings.maxGridColumns,
        read: (s) => s.gridColumns,
        apply: (s, columns) => s.copyWith(gridColumns: columns),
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
      ],
    ),
    RowDef(
      'Desktop button',
      action: SettingsRowAction.toggleDesktopButton,
      toggle: (v, s) => s.showDesktopButton,
    ),
  ]),
  CatDef('Audio', Icons.volume_up_outlined, zone: 'Interface', [
    const RowDef('Interface', isSectionHeading: true),
    RowDef(
      'Sound effects',
      action: SettingsRowAction.toggleSoundEffects,
      toggle: (v, s) => s.soundEffects,
    ),
    RowDef(
      'Effect volume',
      editor: NumberEditor<Settings>(
        minimum: 5,
        maximum: 100,
        step: 5,
        largeStep: 20,
        format: percentLabel,
        read: (s) => (s.soundVolume * 100).round(),
        apply: (s, percent) => s.copyWith(soundVolume: percent / 100),
      ),
      level: (s) => s.soundVolume,
      enabledWhen: (s) => s.soundEffects,
    ),
  ]),

  // --- Zone: Games & apps ----------------------------------------------------
  CatDef('Library', Icons.videogame_asset_outlined, zone: 'Games & apps', [
    const RowDef('Sources', isSectionHeading: true),
    RowDef(
      'Automatic sources',
      value: automaticSourcesSummary,
      navigates: true,
      subRows: [
        RowDef(
          'Steam games',
          action: SettingsRowAction.toggleSteamSource,
          toggle: (v, s) => s.steamSource,
        ),
        RowDef(
          'Close Steam after the game',
          action: SettingsRowAction.toggleCloseSteam,
          toggle: (v, s) => s.closeSteamAfterGame,
          enabledWhen: (s) => s.steamSource,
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
      value: (v, s, strings) => strings.folderCount(s.gameFolders.length),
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
      needsGuideLearning: true,
    ),
    RowDef(
      'Virtual controller',
      editor: _targetGamepadEditor,
      description: 'DualSense enables native gyro and touchpad where supported',
    ),
    const RowDef('Feedback & lighting', isSectionHeading: true),
    RowDef(
      'Vibration',
      editor: _rumbleIntensityEditor,
      needsRumbleControl: true,
    ),
    RowDef('Joystick LEDs', editor: _ledModeEditor, needsLedControl: true),
  ]),
  CatDef('Power & display', Icons.bolt_outlined, zone: 'Hardware & power', [
    const RowDef('Sleep', isSectionHeading: true),
    RowDef(
      'Screen off',
      editor: _screenOffEditor,
      needsScreenBlanking: true,
      description: 'Idle time on the home screen; the machine stays awake',
    ),
    RowDef(
      'Auto sleep',
      editor: _autoSleepEditor,
      needsScreenBlanking: true,
      needsBattery: true,
      description: 'After screen off on battery',
    ),
    RowDef(
      'Smart dock mode',
      action: SettingsRowAction.toggleSmartDock,
      toggle: (v, s) => s.smartDockEnabled,
      needsScreenBlanking: true,
      description:
          'Blanks internal screen and routes audio to HDMI on external display',
    ),
    const RowDef('Battery', isSectionHeading: true),
    RowDef(
      'Charge limit',
      action: SettingsRowAction.toggleChargeLimit,
      toggle: (v, s) => v.chargeLimit == ChargeLimit.on,
      needsChargeLimit: true,
      description: 'Stops before 100 % to spare the battery',
    ),
    RowDef(
      'Low battery warning',
      editor: _lowBatteryWarningEditor,
      needsBattery: true,
    ),
    RowDef(
      'Controller low battery warning',
      editor: _lowControllerBatteryWarningEditor,
      needsBattery: true,
    ),
    RowDef(
      'Auto eco mode',
      value: autoEcoSummary,
      navigates: true,
      needsBattery: true,
      description: 'Caps power and frame rate when battery gets low',
      subRows: [
        RowDef(
          'Auto eco mode',
          action: SettingsRowAction.toggleBatteryEco,
          toggle: (v, s) => s.batteryEcoEnabled,
          needsBattery: true,
          description: 'Caps power and frame rate when battery gets low',
        ),
        RowDef(
          'Eco threshold',
          needsBattery: true,
          enabledWhen: (s) => s.batteryEcoEnabled,
          editor: NumberEditor<Settings>(
            minimum: Settings.minBatteryEcoThresholdPercent,
            maximum: Settings.maxBatteryEcoThresholdPercent,
            step: 5,
            format: percentLabel,
            read: (s) => s.batteryEcoThresholdPercent,
            apply: (s, percent) =>
                s.copyWith(batteryEcoThresholdPercent: percent),
          ),
        ),
        RowDef(
          'Eco TDP',
          needsBattery: true,
          enabledWhen: (s) => s.batteryEcoEnabled,
          editor: NumberEditor<Settings>(
            minimum: Settings.minBatteryEcoTdpWatts,
            maximum: Settings.maxBatteryEcoTdpWatts,
            format: ecoTdpLabel,
            read: (s) => s.batteryEcoTdpWatts,
            apply: (s, watts) => s.copyWith(batteryEcoTdpWatts: watts),
          ),
        ),
        RowDef(
          'Eco FPS limit',
          needsBattery: true,
          enabledWhen: (s) => s.batteryEcoEnabled,
          editor: _ecoFpsEditor,
        ),
      ],
    ),
    RowDef(
      'AC / Battery profile',
      value: acBatterySummary,
      navigates: true,
      needsBattery: true,
      description: 'Switches TDP and refresh rate when plugged or unplugged',
      subRows: [
        RowDef(
          'AC / Battery profile',
          action: SettingsRowAction.toggleAcBatteryProfile,
          toggle: (v, s) => s.acBatteryProfileEnabled,
          needsBattery: true,
          description:
              'Switches TDP and refresh rate when plugged or unplugged',
        ),
        RowDef(
          'AC TDP',
          needsBattery: true,
          enabledWhen: (s) => s.acBatteryProfileEnabled,
          editor: NumberEditor<Settings>(
            minimum: Settings.minPowerSourceTdpWatts,
            maximum: Settings.maxPowerSourceTdpWatts,
            format: ecoTdpLabel,
            read: (s) => s.acTdpWatts,
            apply: (s, watts) => s.copyWith(acTdpWatts: watts),
          ),
        ),
        RowDef(
          'AC refresh rate',
          needsBattery: true,
          enabledWhen: (s) => s.acBatteryProfileEnabled,
          editor: _acRefreshEditor,
        ),
        RowDef(
          'Battery TDP',
          needsBattery: true,
          enabledWhen: (s) => s.acBatteryProfileEnabled,
          editor: NumberEditor<Settings>(
            minimum: Settings.minPowerSourceTdpWatts,
            maximum: Settings.maxPowerSourceTdpWatts,
            format: ecoTdpLabel,
            read: (s) => s.batteryTdpWatts,
            apply: (s, watts) => s.copyWith(batteryTdpWatts: watts),
          ),
        ),
        RowDef(
          'Battery refresh rate',
          needsBattery: true,
          enabledWhen: (s) => s.acBatteryProfileEnabled,
          editor: _batteryRefreshEditor,
        ),
      ],
    ),
  ]),

  // --- Zone: System ----------------------------------------------------------
  CatDef('System', Icons.settings_outlined, [
    const RowDef('General', isSectionHeading: true),
    RowDef('Language', editor: _languageEditor),
    const RowDef('Device', isSectionHeading: true),
    RowDef('Version', value: (v, s, strings) => kAppVersion),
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
  ]),
];

/// A machine detail the backend could not read still has a row: an empty value
/// would read as a broken page rather than as a missing capability.
String _orUnknown(String? value, AppStrings strings) =>
    value ?? strings.text('Unknown');
