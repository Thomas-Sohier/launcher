// Attribution des appids gamescope aux fenêtres, sans X11.

import 'package:switch_launcher/src/lifecycle/ports/compositor_port.dart';

/// Appid du launcher et début de la plage attribuée aux applications.
///
/// Les vrais appids Steam sont de petits entiers (millions) et ceux des
/// raccourcis non-Steam portent le bit 31 (`>= 0x80000000`). La plage
/// `0x7F000000..0x7FFFFFFF` est entre les deux : aucune collision possible.
const int gamescopeLauncherAppId = 0x7F000000;

/// Dernier appid attribuable avant de reboucler sur le premier.
const int gamescopeLastAppId = 0x7FFFFFFF;

/// Table fenêtre → appid.
class GamescopeAppIds {
  /// [next] : premier candidat de [allocate].
  GamescopeAppIds({int next = gamescopeLauncherAppId + 1}) : _next = next;

  int _next;
  final Map<int, int> _appIds = {};

  int? operator [](int window) => _appIds[window];

  void operator []=(int window, int appId) => _appIds[window] = appId;

  void remove(int window) => _appIds.remove(window);

  /// Dernière fenêtre inscrite portant [appId].
  int? windowOf(int appId) => _appIds.entries
      .where((e) => e.value == appId)
      .map((e) => e.key)
      .lastOrNull;

  /// Prochain appid qu'aucune fenêtre ne porte ; il n'est inscrit qu'avec
  /// `[]=`, une fois posé sur la fenêtre.
  int allocate() {
    final inUse = _appIds.values.toSet();
    for (var i = 0; i <= gamescopeLastAppId - gamescopeLauncherAppId; i++) {
      final candidate = _next;
      _next = candidate >= gamescopeLastAppId
          ? gamescopeLauncherAppId + 1
          : candidate + 1;
      if (!inUse.contains(candidate)) return candidate;
    }
    throw const CompositorException('gamescope: no free appid');
  }
}
