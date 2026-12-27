// The "remove it?" prompt of Settings, for an added application, a game folder
// or a saved connection. It lives in the shared modal slot; only what the
// launcher or the system remembers goes, never a file.

import 'package:flutter/foundation.dart';

import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// Rows of the prompt; cancel comes first and is the default.
enum RemoveChoice { cancel, remove }

/// What the prompt is about to forget.
enum RemoveTarget {
  application,
  gameFolder,
  wifiNetwork,
  bluetoothDevice,
  wireGuardTunnel,

  /// The look of the launcher, back to its defaults.
  interfaceSettings,
}

@immutable
class RemoveConfirmState implements LauncherModal {
  const RemoveConfirmState(
    this.target,
    this.id, {
    required this.name,
    this.selected = RemoveChoice.cancel,
  });

  final RemoveTarget target;

  /// The application or tunnel id, the folder path, the network name or the
  /// device address. Empty for the interface settings.
  final String id;

  /// How the prompt names it.
  final String name;
  final RemoveChoice selected;

  RemoveConfirmState at(RemoveChoice choice) =>
      RemoveConfirmState(target, id, name: name, selected: choice);

  RemoveConfirmState moved(int delta) =>
      at(cycleChoice(RemoveChoice.values, selected, delta));

  @override
  bool operator ==(Object other) =>
      other is RemoveConfirmState &&
      target == other.target &&
      id == other.id &&
      name == other.name &&
      selected == other.selected;

  @override
  int get hashCode => Object.hash(target, id, name, selected);
}
