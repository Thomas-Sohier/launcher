import 'package:launcher_bluetooth/launcher_bluetooth.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_network/launcher_network.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/app_version.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/domain/home_order.dart';
import 'package:switch_launcher/src/domain/update_channel.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/models/library_filter.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/profile/models/profile_avatar.dart';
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

part 'settings_schema_editors.dart';
part 'settings_schema_hardware.dart';
part 'settings_schema_interface.dart';
part 'settings_schema_library.dart';
part 'settings_schema_system.dart';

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
  storage,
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

final List<CatDef> kSettingsSchema = [
  ..._interfaceCategories,
  ..._libraryCategories,
  ..._hardwareCategories,
  ..._systemCategories,
];
