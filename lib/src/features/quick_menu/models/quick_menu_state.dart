import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

enum QuickRow { brightness, volume, performance, tdp }

/// The quick menu while it is up: which row is highlighted.
@immutable
class QuickMenuState implements LauncherModal {
  const QuickMenuState([this.selected = QuickRow.brightness]);

  final QuickRow selected;

  /// Next enabled row in [delta] direction, wrapping; stays when none else.
  QuickMenuState moved(int delta, QuickSettings settings) {
    const order = QuickRow.values;
    var index = order.indexOf(selected);
    for (var i = 0; i < order.length; i++) {
      index = (index + delta + order.length) % order.length;
      if (rowEnabled(order[index], settings)) {
        return QuickMenuState(order[index]);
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

bool rowEnabled(QuickRow row, QuickSettings s) => switch (row) {
  QuickRow.brightness => s.brightness != null,
  QuickRow.volume => s.volume != null,
  QuickRow.performance => s.hasProfiles,
  QuickRow.tdp => s.tdp != null,
};
