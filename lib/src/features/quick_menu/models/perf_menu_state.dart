// État de l'onglet Performance : valeurs d'affichage et d'overlay lues à
// l'ouverture, jeu en cours et portée des modifications.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';

@immutable
class PerfMenuState {
  const PerfMenuState({
    this.display = DisplayPerfState.unavailable,
    this.overlay,
    this.overlayAvailable = false,
    this.appId,
    this.appTitle,
    this.perGame = false,
    this.hasOverride = false,
  });

  static const unavailable = PerfMenuState();

  final DisplayPerfState display;
  final PerfOverlayLevel? overlay;
  final bool overlayAvailable;

  /// Jeu au premier plan ; nul depuis l'accueil (portée globale seule).
  final String? appId;
  final String? appTitle;

  /// Portée « Ce jeu » : les modifications vont au profil du jeu.
  final bool perGame;

  /// Le jeu a un profil propre actif.
  final bool hasOverride;

  bool get hasGame => appId != null;

  PerfMenuState copyWith({
    DisplayPerfState? display,
    PerfOverlayLevel? overlay,
    bool? perGame,
    bool? hasOverride,
  }) => PerfMenuState(
    display: display ?? this.display,
    overlay: overlay ?? this.overlay,
    overlayAvailable: overlayAvailable,
    appId: appId,
    appTitle: appTitle,
    perGame: perGame ?? this.perGame,
    hasOverride: hasOverride ?? this.hasOverride,
  );
}
