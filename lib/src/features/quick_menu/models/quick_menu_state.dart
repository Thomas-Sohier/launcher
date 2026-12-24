// State of the quick menu, pure and immutable, and the one rule saying which
// rows exist: the widget draws [quickLines] and the input moves through them.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/audio/application/audio_route_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart'
    as mako_mod;
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart'
    as opti_mod;
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/providers/epp_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// What the menu can put on a line: one of its own rows, or an option the
/// player added.
sealed class QuickItem {
  /// Drawn as a tile, switched with A.
  bool get isTile;

  /// Part of the game (or default) profile.
  bool get inProfile;
}

/// An enhancement option added from Settings › Graphics (`quick_pins`), shown
/// with the profile rows, before the advanced ones.
@immutable
final class QuickPin implements QuickItem {
  const QuickPin(this.option);

  final EnhancementOption option;

  @override
  bool get isTile => false;
  @override
  bool get inProfile => true;

  @override
  bool operator ==(Object other) =>
      other is QuickPin && other.option.key == option.key;

  @override
  int get hashCode => option.key.hashCode;
}

/// Expandable section toggle row inside a quick menu tab.
@immutable
final class QuickSectionToggle implements QuickItem {
  const QuickSectionToggle(this.id);

  final String id;

  static const mako = QuickSectionToggle('mako');
  static const optiscaler = QuickSectionToggle('optiscaler');
  static const graphicsExperts = QuickSectionToggle('graphics_experts');

  static QuickSectionToggle forSubMenu(QuickSubMenu sub) => switch (sub) {
    QuickSubMenu.mako => mako,
    QuickSubMenu.optiscaler => optiscaler,
  };

  /// The graphics engine controlled by this accordion header, or null for the
  /// nested expert settings toggle.
  QuickSubMenu? get subMenu => switch (id) {
    'mako' => QuickSubMenu.mako,
    'optiscaler' => QuickSubMenu.optiscaler,
    _ => null,
  };

  @override
  bool get isTile => false;
  @override
  bool get inProfile => true;

  @override
  bool operator ==(Object other) =>
      other is QuickSectionToggle && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Every row, in display order. The three radios share one line, the two
/// controller sensors the next; the rows from [performance] on form the profile
/// section, [tdp] and after sit under [advanced].
enum QuickRow implements QuickItem {
  brightness,
  volume,
  audioOutput,
  wifi,
  bluetooth,
  airplane,
  touchpad,
  gyroscope,
  performance,
  fpsLimit,
  scalingFilter,
  overlay,
  mako,
  optiscaler,
  advanced,
  tdp,
  gpuClock,
  cpuBoost,
  smt,
  cpuCores,
  epp,
  sharpness,
  gyroMode;

  bool get isRadio => this == wifi || this == bluetooth || this == airplane;

  /// The controller sensor behind this row, if any.
  PadSensor? get sensor => switch (this) {
    touchpad => PadSensor.touchpad,
    gyroscope => PadSensor.gyroscope,
    _ => null,
  };

  @override
  bool get isTile => isRadio || sensor != null;

  @override
  bool get inProfile => index >= performance.index;

  bool get isAdvanced => index > advanced.index;
}

/// A mode of the segmented control, hit by a finger.
@immutable
class QuickSegment {
  const QuickSegment(this.profile);

  final String profile;

  @override
  bool operator ==(Object other) =>
      other is QuickSegment && other.profile == profile;

  @override
  int get hashCode => profile.hashCode;
}

/// Dedicated enhancement sub-menus opened from the quick menu.
enum QuickSubMenu {
  mako('MAKO', QuickRow.mako),
  optiscaler('OptiScaler', QuickRow.optiscaler);

  const QuickSubMenu(this.title, this.row);

  final String title;
  final QuickRow row;

  Enhancement get enhancement => switch (this) {
    QuickSubMenu.mako => mako_mod.mako,
    QuickSubMenu.optiscaler => opti_mod.optiscaler,
  };
}

/// Option lines shown inside a dedicated [QuickSubMenu] (excluding global-only
/// policy switches such as Steam or Flatpak).
List<List<QuickItem>> quickSubMenuLines(
  QuickSubMenu subMenu, {
  bool includeAdvanced = true,
}) => [
  for (final option in subMenu.enhancement.options)
    if (!option.globalOnly && (includeAdvanced || !option.advanced))
      [QuickPin(option)],
];

/// Whether [row] belongs in the collapsible expert section for the current
/// [QuickSettings]. TDP is promoted directly under Performance while the
/// `custom` profile is active with a readable TDP range.
bool isQuickRowInAdvanced(QuickRow row, QuickSettings s) => switch (row) {
  QuickRow.tdp => !(s.profile == customProfile && s.tdp != null),
  QuickRow.touchpad || QuickRow.gyroscope || QuickRow.scalingFilter => true,
  _ => row.isAdvanced,
};

/// Whether the machine can offer [row] at all; a row it cannot is not drawn.
bool rowAvailable(
  QuickRow row,
  QuickSettings s,
  PerfMenuState p, [
  ConnectivityStatus radios = ConnectivityStatus.unavailable,
  PadSensors sensors = PadSensors.unavailable,
  List<AudioRoute> audioRoutes = const [],
  EppState epp = EppState.unavailable,
  Set<QuickSubMenu> subMenus = const {},
]) => switch (row) {
  QuickRow.brightness => s.brightness != null,
  QuickRow.volume => s.volume != null,
  QuickRow.audioOutput => audioRoutes.length >= 2,
  QuickRow.wifi => radios.wifi != null,
  QuickRow.bluetooth => radios.bluetooth != null,
  QuickRow.airplane => radios.airplane != null,
  QuickRow.touchpad => sensors.touchpad != null,
  QuickRow.gyroscope => sensors.gyroscope != null,
  QuickRow.performance => s.profiles.isNotEmpty,
  QuickRow.fpsLimit => p.display.fpsLimit != null,
  QuickRow.scalingFilter => p.display.scalingFilter != null,
  QuickRow.overlay => p.overlayAvailable,
  QuickRow.mako => subMenus.contains(QuickSubMenu.mako),
  QuickRow.optiscaler => subMenus.contains(QuickSubMenu.optiscaler),
  QuickRow.advanced => QuickRow.values.any(
    (r) =>
        isQuickRowInAdvanced(r, s) &&
        rowAvailable(r, s, p, radios, sensors, audioRoutes, epp, subMenus),
  ),
  // Outside the custom profile, adjusting it switches to that profile first.
  QuickRow.tdp => s.tdp != null || s.profiles.contains(customProfile),
  QuickRow.gpuClock => s.gpuClock != null,
  QuickRow.cpuBoost => s.cpuBoost != null,
  QuickRow.smt => s.smtEnabled != null,
  QuickRow.cpuCores => s.cpuCores != null,
  QuickRow.epp => epp.isSupported,
  // Only the FSR and NIS filters sharpen.
  QuickRow.sharpness =>
    p.display.sharpness != null &&
        (p.display.scalingFilter == ScalingFilter.fsr ||
            p.display.scalingFilter == ScalingFilter.nis),
  QuickRow.gyroMode => false,
};

/// Why an available row cannot be driven right now (English, translated by the
/// widget), or null.
String? rowBlockedReason(QuickRow row, QuickSettings s, PerfMenuState p) =>
    switch (row) {
      QuickRow.performance when s.profile == null =>
        'The current mode cannot be read',
      QuickRow.overlay when p.overlay == null =>
        'The current display level cannot be read',
      _ => null,
    };

/// Available and not blocked: left / right / A do something.
bool rowEnabled(
  QuickRow row,
  QuickSettings s,
  PerfMenuState p, [
  ConnectivityStatus radios = ConnectivityStatus.unavailable,
  PadSensors sensors = PadSensors.unavailable,
  List<AudioRoute> audioRoutes = const [],
  EppState epp = EppState.unavailable,
]) =>
    rowAvailable(row, s, p, radios, sensors, audioRoutes, epp) &&
    rowBlockedReason(row, s, p) == null;

/// Same as [rowAvailable], with optional named [controllerProfileSupported]
/// for [QuickRow.gyroMode].
bool quickRowAvailable(
  QuickRow row,
  QuickSettings s,
  PerfMenuState p, {
  ConnectivityStatus radios = ConnectivityStatus.unavailable,
  PadSensors sensors = PadSensors.unavailable,
  List<AudioRoute> audioRoutes = const [],
  EppState epp = EppState.unavailable,
  Set<QuickSubMenu> subMenus = const {},
  bool controllerProfileSupported = false,
}) => switch (row) {
  QuickRow.gyroMode => controllerProfileSupported,
  QuickRow.advanced => QuickRow.values.any(
    (r) =>
        isQuickRowInAdvanced(r, s) &&
        quickRowAvailable(
          r,
          s,
          p,
          radios: radios,
          sensors: sensors,
          audioRoutes: audioRoutes,
          epp: epp,
          subMenus: subMenus,
          controllerProfileSupported: controllerProfileSupported,
        ),
  ),
  _ => rowAvailable(row, s, p, radios, sensors, audioRoutes, epp, subMenus),
};

/// Same as [rowEnabled], with optional named [controllerProfileSupported].
bool quickRowEnabled(
  QuickRow row,
  QuickSettings s,
  PerfMenuState p, {
  ConnectivityStatus radios = ConnectivityStatus.unavailable,
  PadSensors sensors = PadSensors.unavailable,
  List<AudioRoute> audioRoutes = const [],
  EppState epp = EppState.unavailable,
  bool controllerProfileSupported = false,
}) =>
    quickRowAvailable(
      row,
      s,
      p,
      radios: radios,
      sensors: sensors,
      audioRoutes: audioRoutes,
      epp: epp,
      controllerProfileSupported: controllerProfileSupported,
    ) &&
    rowBlockedReason(row, s, p) == null;

/// Resolves which graphics engine accordion is currently expanded among
/// [subMenus]. Returns null when the user explicitly collapsed all accordions,
/// or falls back to the first available engine if [requested] is not present.
QuickSubMenu? resolveExpandedGraphics(
  Set<QuickSubMenu> subMenus,
  QuickSubMenu? requested,
) {
  if (requested == null || subMenus.isEmpty) return null;
  if (subMenus.contains(requested)) return requested;
  for (final sub in QuickSubMenu.values) {
    if (subMenus.contains(sub)) return sub;
  }
  return null;
}

/// Option lines shown in the dedicated Graphics tab for the detected systems.
/// Each detected system is rendered as an exclusive full-height accordion:
/// only [expanded] shows its options; the other stays collapsed to its header.
/// Expert options (`advanced: true`) stay behind
/// [QuickSectionToggle.graphicsExperts] inside their owning engine.
List<List<QuickItem>> quickGraphicsLines(
  Set<QuickSubMenu> subMenus, {
  QuickSubMenu? expanded = QuickSubMenu.mako,
  bool expertsOpen = false,
}) {
  final open = resolveExpandedGraphics(subMenus, expanded);
  final result = <List<QuickItem>>[];
  for (final sub in QuickSubMenu.values) {
    if (!subMenus.contains(sub)) continue;
    result.add([QuickSectionToggle.forSubMenu(sub)]);
    if (sub != open) continue;
    final essentials = <List<QuickItem>>[];
    final experts = <List<QuickItem>>[];
    for (final option in sub.enhancement.options) {
      if (option.globalOnly) continue;
      if (option.advanced) {
        experts.add([QuickPin(option)]);
      } else {
        essentials.add([QuickPin(option)]);
      }
    }
    result.addAll(essentials);
    if (experts.isNotEmpty) {
      result.add([QuickSectionToggle.graphicsExperts]);
      if (expertsOpen) result.addAll(experts);
    }
  }
  return result;
}

/// The lines on screen, top to bottom; only the tile lines have several rows.
List<List<QuickItem>> quickLines(
  QuickSettings s,
  PerfMenuState p,
  ConnectivityStatus radios, {
  PadSensors sensors = PadSensors.unavailable,
  List<AudioRoute> audioRoutes = const [],
  EppState epp = EppState.unavailable,
  List<QuickPin> pins = const [],
  Set<QuickSubMenu> subMenus = const {},
  bool controllerProfileSupported = false,
  required bool advancedOpen,
}) {
  bool shown(QuickRow row) =>
      (advancedOpen || !isQuickRowInAdvanced(row, s)) &&
      quickRowAvailable(
        row,
        s,
        p,
        radios: radios,
        sensors: sensors,
        audioRoutes: audioRoutes,
        epp: epp,
        subMenus: subMenus,
        controllerProfileSupported: controllerProfileSupported,
      );
  final tdpDirect =
      !isQuickRowInAdvanced(QuickRow.tdp, s) && shown(QuickRow.tdp);
  final radioTiles = QuickRow.values
      .where((row) => row.isRadio && shown(row))
      .toList();
  final sensorTiles = QuickRow.values
      .where((row) => row.sensor != null && shown(row))
      .toList();
  final top = <List<QuickItem>>[
    for (final row in QuickRow.values)
      if (!row.inProfile && !isQuickRowInAdvanced(row, s)) ...[
        if (row == QuickRow.wifi && radioTiles.isNotEmpty)
          radioTiles
        else if (!row.isTile && shown(row))
          [row],
      ],
  ];
  final basicProfile = <List<QuickItem>>[
    for (final row in QuickRow.values)
      if (row.inProfile &&
          row != QuickRow.advanced &&
          !isQuickRowInAdvanced(row, s) &&
          !(row == QuickRow.tdp && tdpDirect)) ...[
        if (shown(row)) [row],
        if (row == QuickRow.performance && tdpDirect) [QuickRow.tdp],
      ],
  ];
  final advancedChildren = <List<QuickItem>>[
    if (advancedOpen && sensorTiles.isNotEmpty) sensorTiles,
    if (advancedOpen) ...[
      for (final row in QuickRow.values)
        if (!row.isTile &&
            row != QuickRow.scalingFilter &&
            row != QuickRow.sharpness &&
            isQuickRowInAdvanced(row, s) &&
            shown(row))
          [row],
      if (shown(QuickRow.scalingFilter)) [QuickRow.scalingFilter],
      if (shown(QuickRow.sharpness)) [QuickRow.sharpness],
    ],
  ];
  return [
    ...top,
    ...basicProfile,
    for (final pin in pins) [pin],
    if (shown(QuickRow.advanced)) [QuickRow.advanced],
    ...advancedChildren,
  ];
}

/// Active tab inside the quick menu panel.
enum QuickMenuTab { controls, graphics, performance }

/// The quick menu while it is up.
@immutable
class QuickMenuState implements LauncherModal {
  const QuickMenuState({
    this.selected = QuickRow.brightness,
    this.advancedOpen = false,
    this.expandedGraphics = QuickSubMenu.mako,
    this.graphicsExpertsOpen = false,
    this.loaded = true,
    this.tab = QuickMenuTab.controls,
    this.subMenu,
    this.help,
  });

  final QuickItem selected;
  final bool advancedOpen;

  /// Which engine accordion is expanded inside the Graphics tab, or null when
  /// collapsed.
  final QuickSubMenu? expandedGraphics;
  final bool graphicsExpertsOpen;

  /// False until the values have been read once: nothing is declared
  /// unavailable before that.
  final bool loaded;

  /// Active tab: controls (sliders/profile), graphics, or live performance.
  final QuickMenuTab tab;

  /// Active enhancement sub-menu (MAKO or OptiScaler), or null for the root
  /// quick menu view.
  final QuickSubMenu? subMenu;

  /// Optional help bubble shown over the quick menu for the focused row.
  final HelpBubbleState? help;

  QuickMenuState copyWith({
    QuickItem? selected,
    bool? advancedOpen,
    QuickSubMenu? expandedGraphics,
    bool clearExpandedGraphics = false,
    bool? graphicsExpertsOpen,
    bool? loaded,
    QuickMenuTab? tab,
    QuickSubMenu? subMenu,
    bool clearSubMenu = false,
    HelpBubbleState? help,
    bool clearHelp = false,
  }) => QuickMenuState(
    selected: selected ?? this.selected,
    advancedOpen: advancedOpen ?? this.advancedOpen,
    expandedGraphics: clearExpandedGraphics
        ? null
        : (expandedGraphics ?? this.expandedGraphics),
    graphicsExpertsOpen: graphicsExpertsOpen ?? this.graphicsExpertsOpen,
    loaded: loaded ?? this.loaded,
    tab: tab ?? this.tab,
    subMenu: clearSubMenu ? null : (subMenu ?? this.subMenu),
    help: clearHelp ? null : (help ?? this.help),
  );

  QuickMenuState at(QuickItem row) => copyWith(selected: row, clearHelp: true);

  /// One line up or down, wrapping; keeps the current column clamped to the
  /// target line's length.
  QuickMenuState moved(int delta, List<List<QuickItem>> lines) {
    if (lines.isEmpty) return this;
    final index = lines.indexWhere((line) => line.contains(selected));
    if (index < 0) {
      final next = delta > 0 ? 0 : lines.length - 1;
      return at(lines[next].first);
    }
    final col = lines[index].indexOf(selected);
    final next = (index + delta) % lines.length;
    final target = lines[next];
    return at(target[col.clamp(0, target.length - 1)]);
  }

  /// Left or right inside a line of several rows; stays at its ends.
  QuickMenuState sideways(int delta, List<List<QuickItem>> lines) {
    for (final line in lines) {
      final i = line.indexOf(selected);
      if (i < 0) continue;
      return at(line[(i + delta).clamp(0, line.length - 1)]);
    }
    return this;
  }

  @override
  bool operator ==(Object other) =>
      other is QuickMenuState &&
      other.selected == selected &&
      other.advancedOpen == advancedOpen &&
      other.expandedGraphics == expandedGraphics &&
      other.graphicsExpertsOpen == graphicsExpertsOpen &&
      other.loaded == loaded &&
      other.tab == tab &&
      other.subMenu == subMenu &&
      other.help == help;

  @override
  int get hashCode => Object.hash(
    selected,
    advancedOpen,
    expandedGraphics,
    graphicsExpertsOpen,
    loaded,
    tab,
    subMenu,
    help,
  );
}
