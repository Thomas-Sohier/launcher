// The "remove it?" prompt of Settings, for an added application or a game
// folder. It lives in the shared modal slot; only the configuration entry
// goes, never a file.

import 'package:flutter/foundation.dart';

import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// Rows of the prompt; cancel comes first and is the default.
enum RemoveChoice { cancel, remove }

/// What the prompt is about to forget.
enum RemoveTarget { application, gameFolder }

@immutable
class RemoveConfirmState implements LauncherModal {
  const RemoveConfirmState(
    this.target,
    this.id, {
    required this.name,
    this.selected = RemoveChoice.cancel,
  });

  final RemoveTarget target;

  /// The application id, or the folder path.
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
