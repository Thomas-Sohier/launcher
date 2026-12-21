import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

enum QuickTab { quick, performance }

/// Rows of both tabs, in display order: [brightness], [volume] and the radios
/// ([wifi], [bluetooth], [airplane]) belong to the Quick tab, the others to
/// Performance.
enum QuickRow {
  brightness,
  volume,
  wifi,
  bluetooth,
  airplane,
  scope,
  overlay,
  fpsLimit,
  performance,
  tdp,
  gpuClock,
  scalingFilter,
  sharpness;

  QuickTab get tab =>
      index <= airplane.index ? QuickTab.quick : QuickTab.performance;
}

/// The quick menu while it is up: which row is highlighted (its tab follows).
@immutable
class QuickMenuState implements LauncherModal {
  const QuickMenuState([this.selected = QuickRow.brightness]);

  final QuickRow selected;

  QuickTab get tab => selected.tab;

  /// Next enabled row of the same tab in [delta] direction, wrapping; stays
  /// when none else.
  QuickMenuState moved(
    int delta,
    QuickSettings settings,
    PerfMenuState perf, [
    ConnectivityStatus radios = ConnectivityStatus.unavailable,
  ]) {
    final order = [
      for (final r in QuickRow.values)
        if (r.tab == tab) r,
    ];
    var index = order.indexOf(selected);
    for (var i = 0; i < order.length; i++) {
      index = (index + delta + order.length) % order.length;
      if (rowEnabled(order[index], settings, perf, radios)) {
        return QuickMenuState(order[index]);
      }
    }
    return this;
  }

  /// The other tab (L / R), on its first enabled row; stays on the same tab
  /// when it has no enabled row.
  QuickMenuState withTab(
    QuickTab target,
    QuickSettings settings,
    PerfMenuState perf, [
    ConnectivityStatus radios = ConnectivityStatus.unavailable,
  ]) {
    for (final r in QuickRow.values) {
      if (r.tab == target && rowEnabled(r, settings, perf, radios)) {
        return QuickMenuState(r);
      }
    }
    return this;
  }

  @override
  bool operator ==(Object other) =>
      other is QuickMenuState && other.selected == selected;

  @override
  int get hashCode => selected.hashCode;
}

bool rowEnabled(
  QuickRow row,
  QuickSettings s,
  PerfMenuState p, [
  ConnectivityStatus radios = ConnectivityStatus.unavailable,
]) => switch (row) {
  QuickRow.brightness => s.brightness != null,
  QuickRow.volume => s.volume != null,
  QuickRow.wifi => radios.wifi != null,
  QuickRow.bluetooth => radios.bluetooth != null,
  QuickRow.airplane => radios.airplane != null,
  QuickRow.scope => p.hasGame,
  QuickRow.overlay => p.overlayAvailable,
  QuickRow.fpsLimit => p.display.fpsLimit != null,
  QuickRow.performance => s.hasProfiles,
  QuickRow.tdp => s.tdp != null,
  QuickRow.gpuClock => s.gpuClock != null,
  QuickRow.scalingFilter => p.display.scalingFilter != null,
  QuickRow.sharpness => p.display.sharpness != null,
};
