/// Paramètres strictement nécessaires à l'orchestrateur de cycle de vie.
/// Les réglages visuels ne franchissent pas cette frontière.
class LifecycleOptions {
  const LifecycleOptions({
    required this.launchTimeout,
    required this.closeTimeout,
    this.isolationTimeout = const Duration(seconds: 2),
    this.steamWindowTimeout = const Duration(minutes: 3),
  });

  final Duration launchTimeout;

  /// Wait for a Steam game's window once the game has started: a Proton
  /// game can compile shaders for minutes before its first window.
  final Duration steamWindowTimeout;
  final Duration closeTimeout;
  final Duration isolationTimeout;
}
