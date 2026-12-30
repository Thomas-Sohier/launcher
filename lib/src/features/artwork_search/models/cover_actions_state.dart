import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_search_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// Actions offered when opening "Cover & game info" on an application page.
enum CoverAction {
  /// Search Steam Store & SteamGridDB by the app's title (or Steam AppID).
  searchOnline,

  /// Open the virtual keyboard immediately to target a specific game title or
  /// provider ID (Steam AppID / sgdb:ID), then search.
  targetGame,

  /// Pick a local image file from disk (manual apps only).
  chooseLocalFile,

  /// Clear the custom cover override back to default.
  resetCover,
}

/// Modal state for the "Cover & game info" intermediate action picker.
@immutable
class CoverActionsState implements LauncherModal {
  const CoverActionsState({
    required this.target,
    required this.canBrowseLocal,
    required this.canResetCover,
    this.selected = CoverAction.searchOnline,
  });

  final ArtworkSearchTarget target;
  final bool canBrowseLocal;
  final bool canResetCover;
  final CoverAction selected;

  List<CoverAction> get rows => [
    CoverAction.searchOnline,
    CoverAction.targetGame,
    if (canBrowseLocal) CoverAction.chooseLocalFile,
    if (canResetCover) CoverAction.resetCover,
  ];

  CoverActionsState moved(int delta) =>
      copyWith(selected: cycleChoice(rows, selected, delta));

  CoverActionsState copyWith({CoverAction? selected}) => CoverActionsState(
    target: target,
    canBrowseLocal: canBrowseLocal,
    canResetCover: canResetCover,
    selected: selected ?? this.selected,
  );

  @override
  bool operator ==(Object other) =>
      other is CoverActionsState &&
      other.target == target &&
      other.canBrowseLocal == canBrowseLocal &&
      other.canResetCover == canResetCover &&
      other.selected == selected;

  @override
  int get hashCode =>
      Object.hash(target, canBrowseLocal, canResetCover, selected);
}
