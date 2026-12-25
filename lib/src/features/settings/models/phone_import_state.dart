// The two modals of the WireGuard import from a phone: the code to scan, then
// the tunnel received, added only once the player agrees.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/network/application/wireguard_config.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// The code is on screen. The page behind it lives as long as this dialog
/// (`phoneImportLinkProvider`).
@immutable
final class PhoneImportState implements LauncherModal {
  const PhoneImportState();

  @override
  bool operator ==(Object other) => other is PhoneImportState;

  @override
  int get hashCode => (PhoneImportState).hashCode;
}

/// Rows of the confirmation; cancel comes first and is the default.
enum TunnelChoice { cancel, add }

/// "Add this tunnel?": the phone was let in by its link alone.
@immutable
final class TunnelConfirmState implements LauncherModal {
  const TunnelConfirmState(this.config, {this.selected = TunnelChoice.cancel});

  final WireGuardConfig config;
  final TunnelChoice selected;

  TunnelConfirmState at(TunnelChoice choice) =>
      TunnelConfirmState(config, selected: choice);

  TunnelConfirmState moved(int delta) =>
      at(cycleChoice(TunnelChoice.values, selected, delta));

  @override
  bool operator ==(Object other) =>
      other is TunnelConfirmState &&
      other.config == config &&
      other.selected == selected;

  @override
  int get hashCode => Object.hash(config, selected);
}
