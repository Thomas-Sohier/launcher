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
import 'package:switch_launcher/src/features/network/models/wireguard_state.dart';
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
/// controller sensors another; the rows from [performance] on form the profile
/// section, [tdp] and after sit under [advanced].
enum QuickRow implements QuickItem {
  brightness,
  volume,
  audioOutput,
  wifi,
  bluetooth,
  airplane,
  wireGuard,
  touchpad,
  gyroscope,
  performance,
  fpsLimit,
  scalingFilter,
  overlay,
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

/// Graphics engines of the Graphics tab, one accordion each.
enum QuickSubMenu {
  mako('MAKO'),
  optiscaler('OptiScaler');

  const QuickSubMenu(this.title);

  final String title;

  Enhancement get enhancement => switch (this) {
    QuickSubMenu.mako => mako_mod.mako,
    QuickSubMenu.optiscaler => opti_mod.optiscaler,
  };
}

/// Whether [row] belongs in the collapsible expert section for the current
/// [QuickSettings]. TDP is promoted directly under Performance while the
/// `custom` profile is active with a readable TDP range.
bool isQuickRowInAdvanced(QuickRow row, QuickSettings s) => switch (row) {
  QuickRow.tdp => !(s.profile == customProfile && s.tdp != null),
  QuickRow.touchpad || QuickRow.gyroscope || QuickRow.scalingFilter => true,
  _ => row.isAdvanced,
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

/// What the machine can do and where it stands: everything that decides which
/// rows exist and which of them answer.
@immutable
class QuickMachine {
  const QuickMachine({
    this.settings = QuickSettings.unavailable,
    this.perf = PerfMenuState.unavailable,
    this.radios = ConnectivityStatus.unavailable,
    this.sensors = PadSensors.unavailable,
    this.audioRoutes = const [],
    this.epp = EppState.unavailable,
    this.controllerProfileSupported = false,
    this.wireGuard = const WireGuardUnavailable(),
  });

  final QuickSettings settings;
  final PerfMenuState perf;
  final ConnectivityStatus radios;
  final PadSensors sensors;
  final List<AudioRoute> audioRoutes;
  final EppState epp;
  final bool controllerProfileSupported;
  final WireGuardState wireGuard;

  /// Whether the machine can offer [row] at all; a row it cannot is not drawn.
  bool available(QuickRow row) => switch (row) {
    QuickRow.brightness => settings.brightness != null,
    QuickRow.volume => settings.volume != null,
    QuickRow.audioOutput => audioRoutes.length >= 2,
    QuickRow.wifi => radios.wifi != null,
    QuickRow.bluetooth => radios.bluetooth != null,
    QuickRow.airplane => radios.airplane != null,
    QuickRow.wireGuard => wireGuard.tunnels.isNotEmpty,
    QuickRow.touchpad => sensors.touchpad != null,
    QuickRow.gyroscope => sensors.gyroscope != null,
    QuickRow.performance => settings.profiles.isNotEmpty,
    QuickRow.fpsLimit => perf.display.fpsLimit != null,
    QuickRow.scalingFilter => perf.display.scalingFilter != null,
    QuickRow.overlay => perf.overlayAvailable,
    QuickRow.advanced => QuickRow.values.any(
      (r) => isQuickRowInAdvanced(r, settings) && available(r),
    ),
    // Outside the custom profile, adjusting it switches to that profile first.
    QuickRow.tdp =>
      settings.tdp != null || settings.profiles.contains(customProfile),
    QuickRow.gpuClock => settings.gpuClock != null,
    QuickRow.cpuBoost => settings.cpuBoost != null,
    QuickRow.smt => settings.smtEnabled != null,
    QuickRow.cpuCores => settings.cpuCores != null,
    QuickRow.epp => epp.isSupported,
    // Only the FSR and NIS filters sharpen.
    QuickRow.sharpness =>
      perf.display.sharpness != null &&
          (perf.display.scalingFilter == ScalingFilter.fsr ||
              perf.display.scalingFilter == ScalingFilter.nis),
    QuickRow.gyroMode => controllerProfileSupported,
  };

  /// Available and not blocked: left / right / A do something.
  bool enabled(QuickRow row) =>
      available(row) && rowBlockedReason(row, settings, perf) == null;
}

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

/// Visible rows of Tab 1 (`QuickMenuTab.controls`), matching `quick_menu.dart`.
List<List<QuickItem>> quickControlsLines(QuickMachine machine) {
  final radioTiles = QuickRow.values
      .where((row) => row.isRadio && machine.available(row))
      .toList();
  final sensorTiles = QuickRow.values
      .where((row) => row.sensor != null && machine.available(row))
      .toList();
  return [
    if (machine.available(QuickRow.brightness)) [QuickRow.brightness],
    if (machine.available(QuickRow.volume)) [QuickRow.volume],
    if (machine.available(QuickRow.audioOutput)) [QuickRow.audioOutput],
    if (radioTiles.isNotEmpty) radioTiles,
    if (machine.available(QuickRow.wireGuard)) [QuickRow.wireGuard],
    if (sensorTiles.isNotEmpty) sensorTiles,
  ];
}

/// Visible rows of Tab 3 (`QuickMenuTab.performance`), matching
/// `quick_menu.dart`.
List<List<QuickItem>> quickPerformanceLines(QuickMachine machine) => [
  for (final row in const [
    QuickRow.performance,
    QuickRow.tdp,
    QuickRow.fpsLimit,
    QuickRow.gpuClock,
    QuickRow.cpuBoost,
    QuickRow.smt,
    QuickRow.cpuCores,
    QuickRow.epp,
    QuickRow.gyroMode,
  ])
    if (machine.available(row)) [row],
];

/// Visible lines for the active tab of [menu].
List<List<QuickItem>> quickTabLines(
  QuickMenuState menu,
  QuickMachine machine, {
  required Set<QuickSubMenu> subMenus,
}) => switch (menu.tab) {
  QuickMenuTab.controls => quickControlsLines(machine),
  QuickMenuTab.graphics => [
    ...quickGraphicsLines(
      subMenus,
      expanded: menu.expandedGraphics,
      expertsOpen: menu.graphicsExpertsOpen,
    ),
    if (machine.available(QuickRow.scalingFilter)) [QuickRow.scalingFilter],
    if (machine.available(QuickRow.sharpness)) [QuickRow.sharpness],
    if (machine.available(QuickRow.overlay)) [QuickRow.overlay],
  ],
  QuickMenuTab.performance => quickPerformanceLines(machine),
};

/// The lines on screen, top to bottom; only the tile lines have several rows.
List<List<QuickItem>> quickLines(
  QuickMachine machine, {
  List<QuickPin> pins = const [],
  required bool advancedOpen,
}) {
  final s = machine.settings;
  bool shown(QuickRow row) =>
      (advancedOpen || !isQuickRowInAdvanced(row, s)) && machine.available(row);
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
    this.tab = QuickMenuTab.controls,
    this.help,
  });

  final QuickItem selected;
  final bool advancedOpen;

  /// Which engine accordion is expanded inside the Graphics tab, or null when
  /// collapsed.
  final QuickSubMenu? expandedGraphics;
  final bool graphicsExpertsOpen;

  /// Active tab: controls (sliders/profile), graphics, or live performance.
  final QuickMenuTab tab;

  /// Optional help bubble shown over the quick menu for the focused row.
  final HelpBubbleState? help;

  QuickMenuState copyWith({
    QuickItem? selected,
    bool? advancedOpen,
    QuickSubMenu? expandedGraphics,
    bool clearExpandedGraphics = false,
    bool? graphicsExpertsOpen,
    QuickMenuTab? tab,
    HelpBubbleState? help,
    bool clearHelp = false,
  }) => QuickMenuState(
    selected: selected ?? this.selected,
    advancedOpen: advancedOpen ?? this.advancedOpen,
    expandedGraphics: clearExpandedGraphics
        ? null
        : (expandedGraphics ?? this.expandedGraphics),
    graphicsExpertsOpen: graphicsExpertsOpen ?? this.graphicsExpertsOpen,
    tab: tab ?? this.tab,
    help: clearHelp ? null : (help ?? this.help),
  );

  QuickMenuState at(QuickItem row) => copyWith(selected: row, clearHelp: true);

  /// Returns [selected] if it appears in [lines], otherwise the first visible
  /// item in [lines] (or [selected] when [lines] is empty).
  QuickItem clampedTo(List<List<QuickItem>> lines) {
    if (lines.any((line) => line.contains(selected))) return selected;
    return lines.isEmpty ? selected : lines.first.first;
  }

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
      other.tab == tab &&
      other.help == help;

  @override
  int get hashCode => Object.hash(
    selected,
    advancedOpen,
    expandedGraphics,
    graphicsExpertsOpen,
    tab,
    help,
  );
}
