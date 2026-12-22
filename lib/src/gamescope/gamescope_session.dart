// Ce que l'environnement dit d'une session gamescope.

/// `GAMESCOPE_WAYLAND_DISPLAY` n'existe que dans les sessions gamescope.
bool isGamescopeSession(Map<String, String> environment) =>
    environment['GAMESCOPE_WAYLAND_DISPLAY']?.isNotEmpty ?? false;

/// Second Xwayland où Steam ouvre les jeux (`STEAM_MULTIPLE_XWAYLANDS=1`) :
/// `:N+1` si `$DISPLAY` vaut `:N` et que son socket existe.
String? nextXwaylandDisplay(
  Map<String, String> environment,
  bool Function(String socketPath) socketExists,
) {
  if (environment['STEAM_MULTIPLE_XWAYLANDS'] != '1') return null;
  final current = RegExp(r'^:(\d+)').firstMatch(environment['DISPLAY'] ?? '');
  if (current == null) return null;
  final next = int.parse(current.group(1)!) + 1;
  return socketExists('/tmp/.X11-unix/X$next') ? ':$next' : null;
}

/// La session de jeu dédiée (sans bureau dessous) : ses fichiers de session
/// déclarent `DesktopNames=gamescope`. Un gamescope imbriqué garde le nom du
/// bureau hôte, qui gère alors lui-même la veille de l'écran.
bool isDedicatedGamescopeSession(Map<String, String> environment) {
  if (!isGamescopeSession(environment)) return false;
  final desktops = (environment['XDG_CURRENT_DESKTOP'] ?? '')
      .toLowerCase()
      .split(':')
      .where((name) => name.isNotEmpty);
  if (desktops.isEmpty) return environment['SWAYSOCK']?.isEmpty ?? true;
  return desktops.contains('gamescope');
}
