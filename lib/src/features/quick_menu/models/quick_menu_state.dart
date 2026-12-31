// State of the quick menu, pure and immutable, and the one rule saying which
// rows exist: [quickTabSections]. The panel draws those sections and the keys
// move through the same lines, so a drawn row can always be reached.
//
// The rows of the design are always there: one the machine cannot drive stays
// on screen, dimmed, with [QuickMachine.blockedReason]. The others (CPU cores,
// EPP…) only exist where they work.

import 'package:flutter/foundation.dart';
import 'package:launcher_audio/launcher_audio.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_network/launcher_network.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart'
    as mako_mod;
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart'
    as opti_mod;
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/shared/modal/launcher_modal.dart';

/// What the menu can put on a line: one of its own rows, or an option the
/// player added.
sealed class QuickItem {
  /// Drawn as a tile, switched with A.
  bool get isTile;
}

/// An enhancement option: a line of its engine in the Graphics tab, or one the
/// player added from Settings › Graphics (`quick_pins`), at the end of the
/// first tab.
@immutable
final class QuickPin implements QuickItem {
  const QuickPin(this.option);

  final EnhancementOption option;

  @override
  bool get isTile => false;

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
  bool operator ==(Object other) =>
      other is QuickSectionToggle && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Every row of the menu's own.
enum QuickRow implements QuickItem {
  brightness,
  volume,
  audioOutput,
  wifi,
  bluetooth,
  airplane,
  wireGuard,
  nightLight,
  microphone,
  touchpad,
  gyroscope,

  /// Opens the virtual keyboard over a running application.
  virtualKeyboard,

  /// Which profile the settings below go to: the default one or the game's.
  scope,
  performance,
  tdp,
  fpsLimit,
  refreshRate,

  /// The "Optimise this game" assistant: A starts or stops it.
  optimize,

  /// Fixed GPU clock on or off; [gpuClock] is its value.
  gpuManual,
  gpuClock,
  cpuBoost,
  smt,
  halfRateShading,

  /// Unfolds the rows the design does not show.
  advanced,
  cpuCores,
  epp,
  gyroMode,
  scalingFilter,
  sharpness,
  overlay,
  hdr;

  bool get isRadio => this == wifi || this == bluetooth || this == airplane;

  /// The controller sensor behind this row, if any.
  PadSensor? get sensor => switch (this) {
    touchpad => PadSensor.touchpad,
    gyroscope => PadSensor.gyroscope,
    _ => null,
  };

  /// The on/off setting of the machine behind this row, if any.
  SystemToggle? get systemToggle => switch (this) {
    nightLight => SystemToggle.nightMode,
    microphone => SystemToggle.microphone,
    hdr => SystemToggle.hdr,
    _ => null,
  };

  @override
  bool get isTile =>
      isRadio || sensor != null || this == nightLight || this == microphone;
}

/// Whether an [EnhancementOption] is a pure binary on/off switch.
bool isQuickToggleOption(EnhancementOption option) =>
    option.choices.length == 2 &&
    option.choices[0].id == 'off' &&
    option.choices[1].id == 'on';

/// Position (0 to 1) of [value] on the slider of [option]; null when it is not
/// a slider.
double? quickPinFraction(EnhancementOption option, String value) =>
    option.key == 'optiscaler_sharpness'
    ? (double.tryParse(value) ?? 0).clamp(0.0, 1.0)
    : null;

/// The choice of a slider [option] nearest to [fraction].
String quickPinChoiceAt(EnhancementOption option, double fraction) {
  var best = 'off';
  var distance = fraction;
  for (final choice in option.choices) {
    final level = double.tryParse(choice.id);
    if (level == null || (level - fraction).abs() >= distance) continue;
    best = choice.id;
    distance = (level - fraction).abs();
  }
  return best;
}

/// Whether [item] is shown as an on/off switch, flipped with A.
bool isQuickToggleItem(QuickItem item) => switch (item) {
  QuickRow.gpuManual ||
  QuickRow.cpuBoost ||
  QuickRow.smt ||
  QuickRow.halfRateShading ||
  QuickRow.hdr => true,
  QuickPin(:final option) => isQuickToggleOption(option),
  _ => false,
};

/// Whether one tap acts on [item] at once, instead of selecting it first.
bool isQuickInstantItem(QuickItem item) =>
    item.isTile ||
    item is QuickSectionToggle ||
    item == QuickRow.advanced ||
    item == QuickRow.optimize ||
    item == QuickRow.wireGuard ||
    item == QuickRow.virtualKeyboard ||
    isQuickToggleItem(item);

/// A value picked directly by a finger, instead of step by step.
@immutable
sealed class QuickTouch {
  const QuickTouch(this.item);

  final QuickItem item;
}

/// A segment of a segmented control.
final class QuickChoice extends QuickTouch {
  const QuickChoice(super.item, this.value);

  final Object value;

  @override
  bool operator ==(Object other) =>
      other is QuickChoice && other.item == item && other.value == value;

  @override
  int get hashCode => Object.hash(item, value);
}

/// A chevron: one step from the current value.
final class QuickStep extends QuickTouch {
  const QuickStep(super.item, this.direction);

  final int direction;

  @override
  bool operator ==(Object other) =>
      other is QuickStep && other.item == item && other.direction == direction;

  @override
  int get hashCode => Object.hash(item, direction);
}

/// A position on a slider, from 0 to 1.
final class QuickLevel extends QuickTouch {
  const QuickLevel(super.item, this.fraction);

  final double fraction;

  @override
  bool operator ==(Object other) =>
      other is QuickLevel && other.item == item && other.fraction == fraction;

  @override
  int get hashCode => Object.hash(item, fraction);
}

/// Graphics engines of the Graphics tab, one accordion each, in display order
/// (the order they act on the picture).
enum QuickSubMenu {
  optiscaler('OptiScaler'),
  mako('MAKO');

  const QuickSubMenu(this.title);

  final String title;

  Enhancement get enhancement => switch (this) {
    QuickSubMenu.mako => mako_mod.mako,
    QuickSubMenu.optiscaler => opti_mod.optiscaler,
  };
}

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
    this.toggles = const SystemToggles(),
    this.externalScreen = false,
    this.frameRateKnown = false,
  });

  final QuickSettings settings;
  final PerfMenuState perf;
  final ConnectivityStatus radios;
  final PadSensors sensors;
  final List<AudioRoute> audioRoutes;
  final EppState epp;
  final bool controllerProfileSupported;
  final WireGuardState wireGuard;
  final SystemToggles toggles;

  /// The session shows on an external screen: the brightness of the built-in
  /// panel would change nothing the player sees.
  final bool externalScreen;

  /// The session says how many frames reach the screen.
  final bool frameRateKnown;

  /// The output in use, the first one while none says it is.
  AudioRoute? get audioRoute =>
      audioRoutes.where((r) => r.isDefault).firstOrNull ??
      audioRoutes.firstOrNull;

  /// Whether the machine can offer [row] at all.
  bool available(QuickRow row) => switch (row) {
    QuickRow.brightness => settings.brightness != null && !externalScreen,
    QuickRow.volume => settings.volume != null,
    QuickRow.audioOutput => audioRoutes.isNotEmpty,
    QuickRow.wifi => radios.wifi != null,
    QuickRow.bluetooth => radios.bluetooth != null,
    QuickRow.airplane => radios.airplane != null,
    QuickRow.wireGuard => wireGuard.tunnels.isNotEmpty,
    QuickRow.nightLight ||
    QuickRow.microphone ||
    QuickRow.hdr => toggles[row.systemToggle!] is ToggleReady,
    QuickRow.touchpad => sensors.touchpad != null,
    QuickRow.gyroscope => sensors.gyroscope != null,
    QuickRow.virtualKeyboard => true,
    QuickRow.scope => perf.hasGame,
    QuickRow.performance => settings.profiles.isNotEmpty,
    // Outside the custom profile, adjusting it switches to that profile first.
    QuickRow.tdp =>
      settings.tdp != null || settings.profiles.contains(customProfile),
    QuickRow.fpsLimit => perf.display.fpsLimit != null,
    QuickRow.refreshRate => perf.display.screenRates.isNotEmpty,
    QuickRow.optimize =>
      perf.hasGame && frameRateKnown && available(QuickRow.tdp),
    QuickRow.gpuManual => settings.gpuClock != null,
    QuickRow.gpuClock => settings.gpuClock?.manual ?? false,
    QuickRow.cpuBoost => settings.cpuBoost != null,
    QuickRow.smt => settings.smtEnabled != null,
    QuickRow.halfRateShading => perf.display.vrs != null,
    QuickRow.advanced => _extraRows.any(available),
    QuickRow.cpuCores => settings.cpuCores != null,
    QuickRow.epp => epp.isSupported,
    QuickRow.gyroMode => controllerProfileSupported,
    QuickRow.scalingFilter => perf.display.scalingFilter != null,
    // Only the FSR and NIS filters sharpen.
    QuickRow.sharpness =>
      perf.display.sharpness != null &&
          (perf.display.scalingFilter == ScalingFilter.fsr ||
              perf.display.scalingFilter == ScalingFilter.nis),
    QuickRow.overlay => perf.overlayAvailable,
  };

  /// Why [row] does nothing right now (English, translated by the widget), or
  /// null when left, right and A act on it.
  String? blockedReason(QuickRow row) => switch (row) {
    QuickRow.audioOutput when audioRoutes.length == 1 =>
      'Only one output detected',
    QuickRow.wireGuard when radios.airplane ?? false =>
      'Turned off by airplane mode',
    QuickRow.wireGuard when !available(row) => 'No tunnel set up',
    QuickRow.scope when !available(row) => 'No game running',
    QuickRow.optimize when !available(QuickRow.tdp) =>
      'The power of this machine cannot be set',
    QuickRow.optimize when !available(row) =>
      'This session gives no frame rate',
    QuickRow.performance when available(row) && settings.profile == null =>
      'The current mode cannot be read',
    QuickRow.refreshRate when available(row) && !_rateKnown =>
      'The current rate cannot be read',
    QuickRow.overlay when available(row) && perf.overlay == null =>
      'The current display level cannot be read',
    _ when available(row) => null,
    QuickRow.brightness => 'Not available on this screen',
    QuickRow.hdr => hdrUnavailableReason,
    _ when row.isTile => 'Not available',
    _ => switch (_fieldOf(row)) {
      final field? => perfUnavailableReason(field, perf.display),
      null => 'Not available on this machine',
    },
  };

  static PerfField? _fieldOf(QuickRow row) => switch (row) {
    QuickRow.fpsLimit => PerfField.fpsLimit,
    QuickRow.refreshRate => PerfField.refreshRate,
    QuickRow.scalingFilter => PerfField.scalingFilter,
    QuickRow.overlay => PerfField.perfOverlayLevel,
    QuickRow.halfRateShading => PerfField.vrs,
    _ => null,
  };

  bool get _rateKnown => perf.display.refreshRate != null;

  /// Left, right and A do something.
  bool enabled(QuickRow row) => blockedReason(row) == null;
}

/// Rows the design does not show, folded under [QuickRow.advanced].
const _extraRows = [QuickRow.cpuCores, QuickRow.epp, QuickRow.gyroMode];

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

/// Options the design shows at once in an open engine.
const _mainOptions = {
  'optiscaler_upscaler',
  'optiscaler_ratio',
  'mako',
  'mako_output',
};

/// Lines of the engines in the Graphics tab: every engine has its header, and
/// only [expanded], when it is among the installed [subMenus], shows its
/// options. An option without effect under the current values ([applies]) is
/// left out. The ones beside [_mainOptions] stay behind
/// [QuickSectionToggle.graphicsExperts] inside their owning engine.
List<List<QuickItem>> quickGraphicsLines(
  Set<QuickSubMenu> subMenus, {
  QuickSubMenu? expanded = QuickSubMenu.optiscaler,
  bool expertsOpen = false,
  bool Function(EnhancementOption option)? applies,
}) {
  final open = resolveExpandedGraphics(subMenus, expanded);
  final result = <List<QuickItem>>[];
  for (final sub in QuickSubMenu.values) {
    result.add([QuickSectionToggle.forSubMenu(sub)]);
    if (sub != open) continue;
    final experts = <List<QuickItem>>[];
    for (final option in sub.enhancement.options) {
      if (option.globalOnly || !(applies?.call(option) ?? true)) continue;
      (_mainOptions.contains(option.key) ? result : experts).add([
        QuickPin(option),
      ]);
    }
    if (experts.isNotEmpty) {
      result.add([QuickSectionToggle.graphicsExperts]);
      if (expertsOpen) result.addAll(experts);
    }
  }
  return result;
}

/// A titled group of lines of a tab.
enum QuickSection {
  screenAudio,
  connections,
  comfort,
  pins,
  engines,
  gamescope,
  scope,
  power,
  advanced,
}

/// One section, its lines top to bottom; only tile lines have several items.
typedef QuickSectionLines = ({
  QuickSection section,
  List<List<QuickItem>> lines,
});

/// What the active tab of [menu] holds, top to bottom: the only list of rows,
/// drawn by the panel and walked by the keys.
List<QuickSectionLines> quickTabSections(
  QuickMenuState menu,
  QuickMachine machine, {
  required Set<QuickSubMenu> subMenus,
  List<QuickPin> pins = const [],
  bool Function(EnhancementOption option)? applies,
}) => switch (menu.tab) {
  QuickMenuTab.controls => [
    (
      section: QuickSection.screenAudio,
      lines: const [
        [QuickRow.brightness],
        [QuickRow.volume],
        [QuickRow.audioOutput],
      ],
    ),
    (
      section: QuickSection.connections,
      lines: const [
        [QuickRow.wifi, QuickRow.bluetooth, QuickRow.airplane],
        [QuickRow.wireGuard],
      ],
    ),
    (
      section: QuickSection.comfort,
      lines: [
        const [QuickRow.nightLight, QuickRow.microphone],
        const [QuickRow.touchpad, QuickRow.gyroscope],
        if (menu.canOpenExternalKeyboard) const [QuickRow.virtualKeyboard],
      ],
    ),
    if (pins.isNotEmpty)
      (
        section: QuickSection.pins,
        lines: [
          for (final pin in pins) [pin],
        ],
      ),
  ],
  QuickMenuTab.graphics => [
    (
      section: QuickSection.engines,
      lines: quickGraphicsLines(
        subMenus,
        expanded: menu.expandedGraphics,
        expertsOpen: menu.graphicsExpertsOpen,
        applies: applies,
      ),
    ),
    (
      section: QuickSection.gamescope,
      lines: [
        const [QuickRow.scalingFilter],
        if (machine.available(QuickRow.sharpness)) const [QuickRow.sharpness],
        const [QuickRow.overlay],
        const [QuickRow.hdr],
      ],
    ),
  ],
  QuickMenuTab.performance => [
    (
      section: QuickSection.scope,
      lines: const [
        [QuickRow.scope],
      ],
    ),
    (
      section: QuickSection.power,
      lines: [
        const [QuickRow.performance],
        const [QuickRow.tdp],
        const [QuickRow.fpsLimit],
        const [QuickRow.refreshRate],
        if (machine.perf.hasGame) const [QuickRow.optimize],
      ],
    ),
    (
      section: QuickSection.advanced,
      lines: [
        const [QuickRow.gpuManual],
        if (machine.available(QuickRow.gpuClock)) const [QuickRow.gpuClock],
        const [QuickRow.cpuBoost],
        const [QuickRow.smt],
        const [QuickRow.halfRateShading],
        if (machine.available(QuickRow.advanced)) ...[
          const [QuickRow.advanced],
          if (menu.advancedOpen)
            for (final row in _extraRows)
              if (machine.available(row)) [row],
        ],
      ],
    ),
  ],
};

/// The lines of [sections], in order: what the keys move through.
List<List<QuickItem>> quickTabLines(List<QuickSectionLines> sections) => [
  for (final (section: _, :lines) in sections) ...lines,
];

/// Active tab inside the quick menu panel.
enum QuickMenuTab { controls, graphics, performance }

/// The quick menu while it is up.
@immutable
class QuickMenuState implements LauncherModal {
  const QuickMenuState({
    this.selected = QuickRow.brightness,
    this.advancedOpen = false,
    this.expandedGraphics = QuickSubMenu.optiscaler,
    this.graphicsExpertsOpen = false,
    this.tab = QuickMenuTab.controls,
    this.help,
    this.canOpenExternalKeyboard = false,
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

  /// True when opened directly over a running app and external key injection
  /// is available, enabling [QuickRow.virtualKeyboard].
  final bool canOpenExternalKeyboard;

  QuickMenuState copyWith({
    QuickItem? selected,
    bool? advancedOpen,
    QuickSubMenu? expandedGraphics,
    bool clearExpandedGraphics = false,
    bool? graphicsExpertsOpen,
    QuickMenuTab? tab,
    HelpBubbleState? help,
    bool clearHelp = false,
    bool? canOpenExternalKeyboard,
  }) => QuickMenuState(
    selected: selected ?? this.selected,
    advancedOpen: advancedOpen ?? this.advancedOpen,
    expandedGraphics: clearExpandedGraphics
        ? null
        : (expandedGraphics ?? this.expandedGraphics),
    graphicsExpertsOpen: graphicsExpertsOpen ?? this.graphicsExpertsOpen,
    tab: tab ?? this.tab,
    help: clearHelp ? null : (help ?? this.help),
    canOpenExternalKeyboard:
        canOpenExternalKeyboard ?? this.canOpenExternalKeyboard,
  );

  QuickMenuState at(QuickItem row) => copyWith(selected: row, clearHelp: true);

  /// [selected] if it appears in [lines], otherwise the first item [acts]
  /// answers for (the first one when none does).
  QuickItem clampedTo(
    List<List<QuickItem>> lines, {
    bool Function(QuickItem item)? acts,
  }) {
    final items = lines.expand((line) => line);
    if (items.isEmpty || items.contains(selected)) return selected;
    return items.firstWhere(
      (i) => acts?.call(i) ?? true,
      orElse: () {
        return items.first;
      },
    );
  }

  /// One line up or down, wrapping; keeps [column] (the current one by
  /// default) clamped to the target line's length.
  QuickMenuState moved(int delta, List<List<QuickItem>> lines, {int? column}) {
    if (lines.isEmpty) return this;
    final index = lines.indexWhere((line) => line.contains(selected));
    if (index < 0) {
      final next = delta > 0 ? 0 : lines.length - 1;
      return at(lines[next].first);
    }
    final col = column ?? lines[index].indexOf(selected);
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
      other.help == help &&
      other.canOpenExternalKeyboard == canOpenExternalKeyboard;

  @override
  int get hashCode => Object.hash(
    selected,
    advancedOpen,
    expandedGraphics,
    graphicsExpertsOpen,
    tab,
    help,
    canOpenExternalKeyboard,
  );
}
