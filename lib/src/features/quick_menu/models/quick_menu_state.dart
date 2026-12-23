// State of the quick menu, pure and immutable, and the one rule saying which
// rows exist: the widget draws [quickLines] and the input moves through them.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/audio/application/audio_route_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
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
  advanced,
  tdp,
  gpuClock,
  cpuBoost,
  smt,
  cpuCores,
  epp,
  sharpness;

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

/// Whether the machine can offer [row] at all; a row it cannot is not drawn.
bool rowAvailable(
  QuickRow row,
  QuickSettings s,
  PerfMenuState p, [
  ConnectivityStatus radios = ConnectivityStatus.unavailable,
  PadSensors sensors = PadSensors.unavailable,
  List<AudioRoute> audioRoutes = const [],
  EppState epp = EppState.unavailable,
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
  QuickRow.advanced => QuickRow.values.any(
    (r) =>
        r.isAdvanced &&
        rowAvailable(r, s, p, radios, sensors, audioRoutes, epp),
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

/// The lines on screen, top to bottom; only the tile lines have several rows.
List<List<QuickItem>> quickLines(
  QuickSettings s,
  PerfMenuState p,
  ConnectivityStatus radios, {
  PadSensors sensors = PadSensors.unavailable,
  List<AudioRoute> audioRoutes = const [],
  EppState epp = EppState.unavailable,
  List<QuickPin> pins = const [],
  required bool advancedOpen,
}) {
  bool shown(QuickRow row) =>
      (advancedOpen || !row.isAdvanced) &&
      rowAvailable(row, s, p, radios, sensors, audioRoutes, epp);
  final radioTiles = QuickRow.values
      .where((row) => row.isRadio && shown(row))
      .toList();
  final sensorTiles = QuickRow.values
      .where((row) => row.sensor != null && shown(row))
      .toList();
  return [
    for (final row in QuickRow.values) ...[
      if (row == QuickRow.advanced)
        for (final pin in pins) [pin],
      if (row == QuickRow.wifi && radioTiles.isNotEmpty)
        radioTiles
      else if (row == QuickRow.touchpad && sensorTiles.isNotEmpty)
        sensorTiles
      else if (!row.isTile && shown(row))
        [row],
    ],
  ];
}

/// Active tab inside the quick menu panel.
enum QuickMenuTab { controls, performance }

/// The quick menu while it is up.
@immutable
class QuickMenuState implements LauncherModal {
  const QuickMenuState({
    this.selected = QuickRow.brightness,
    this.advancedOpen = false,
    this.loaded = true,
    this.tab = QuickMenuTab.controls,
    this.help,
  });

  final QuickItem selected;
  final bool advancedOpen;

  /// False until the values have been read once: nothing is declared
  /// unavailable before that.
  final bool loaded;

  /// Active tab: controls (sliders/profile) or live performance telemetry.
  final QuickMenuTab tab;

  /// Optional help bubble shown over the quick menu for the focused row.
  final HelpBubbleState? help;

  QuickMenuState copyWith({
    QuickItem? selected,
    bool? advancedOpen,
    bool? loaded,
    QuickMenuTab? tab,
    HelpBubbleState? help,
    bool clearHelp = false,
  }) => QuickMenuState(
    selected: selected ?? this.selected,
    advancedOpen: advancedOpen ?? this.advancedOpen,
    loaded: loaded ?? this.loaded,
    tab: tab ?? this.tab,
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
      other.loaded == loaded &&
      other.tab == tab &&
      other.help == help;

  @override
  int get hashCode => Object.hash(selected, advancedOpen, loaded, tab, help);
}
