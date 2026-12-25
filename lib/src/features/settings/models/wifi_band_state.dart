// The "which band?" choice of a saved Wi-Fi network, in the shared modal slot.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

@immutable
class WifiBandState implements LauncherModal {
  const WifiBandState(this.network, this.selected);

  /// Opens on the band in force.
  WifiBandState.of(WifiNetwork network) : this(network, network.band);

  /// As it was when the choice opened.
  final WifiNetwork network;
  final WifiBand selected;

  List<WifiBand> get choices => network.bandChoices;

  WifiBandState at(WifiBand band) => WifiBandState(network, band);

  WifiBandState moved(int delta) => at(cycleChoice(choices, selected, delta));

  @override
  bool operator ==(Object other) =>
      other is WifiBandState &&
      network == other.network &&
      selected == other.selected;

  @override
  int get hashCode => Object.hash(network, selected);
}
