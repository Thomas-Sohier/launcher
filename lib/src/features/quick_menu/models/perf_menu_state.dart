// État de l'onglet Performance : valeurs d'affichage et d'overlay lues à
// l'ouverture et jeu en cours, dont le profil reçoit les modifications.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/perf_overlay_port.dart';

/// Profil que le menu montre et modifie pendant un jeu : celui par défaut
/// (alors en vigueur) ou celui du jeu.
enum PerfScope { defaults, game }

@immutable
class PerfMenuState {
  const PerfMenuState({
    this.display = DisplayPerfState.unavailable,
    this.overlay,
    this.overlayAvailable = false,
    this.appId,
    this.appTitle,
    this.hasOverride = false,
    this.scope = PerfScope.game,
  });

  static const unavailable = PerfMenuState();

  final DisplayPerfState display;
  final PerfOverlayLevel? overlay;
  final bool overlayAvailable;

  /// Jeu au premier plan, qui reçoit les réglages ; nul depuis l'accueil, où
  /// ils vont au global.
  final String? appId;
  final String? appTitle;

  /// Le jeu a un profil propre actif.
  final bool hasOverride;

  /// Sans jeu, le profil par défaut quoi qu'il arrive : voir [targetAppId].
  final PerfScope scope;

  bool get hasGame => appId != null;

  /// Jeu dont le profil reçoit les modifications ; nul pour le profil par
  /// défaut.
  String? get targetAppId => scope == PerfScope.game ? appId : null;

  PerfMenuState copyWith({
    DisplayPerfState? display,
    PerfOverlayLevel? overlay,
    bool? hasOverride,
    PerfScope? scope,
  }) => PerfMenuState(
    display: display ?? this.display,
    overlay: overlay ?? this.overlay,
    overlayAvailable: overlayAvailable,
    appId: appId,
    appTitle: appTitle,
    hasOverride: hasOverride ?? this.hasOverride,
    scope: scope ?? this.scope,
  );

  @override
  bool operator ==(Object other) =>
      other is PerfMenuState &&
      other.display == display &&
      other.overlay == overlay &&
      other.overlayAvailable == overlayAvailable &&
      other.appId == appId &&
      other.appTitle == appTitle &&
      other.hasOverride == hasOverride &&
      other.scope == scope;

  @override
  int get hashCode => Object.hash(
    display,
    overlay,
    overlayAvailable,
    appId,
    appTitle,
    hasOverride,
    scope,
  );
}
