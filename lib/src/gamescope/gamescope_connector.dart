// Ouverture d'une session gamescope : une connexion X11 par Xwayland.

import 'dart:io';

import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/gamescope/gamescope_compositor.dart';
import 'package:switch_launcher/src/gamescope/gamescope_session.dart';
import 'package:switch_launcher/src/lifecycle/ports/compositor_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Ouvre une session X11 ([display] : `$DISPLAY` par défaut).
typedef X11SessionOpener = Future<X11Session> Function({String? display});

class GamescopeConnector implements CompositorConnector {
  const GamescopeConnector({
    required Map<String, String> environment,
    required X11SessionOpener openSession,
    required int launcherPid,
    bool Function(String path) socketExists = _exists,
  }) : _environment = environment,
       _open = openSession,
       _launcherPid = launcherPid,
       _socketExists = socketExists;

  final Map<String, String> _environment;
  final X11SessionOpener _open;

  /// PID du launcher, pour retrouver sa propre fenêtre X11.
  final int _launcherPid;
  final bool Function(String path) _socketExists;

  @override
  Future<CompositorPort> connect() async {
    Log.gamescope.info('compositor: gamescope (X11 sessions)');
    final X11Session primary;
    try {
      primary = await _open();
    } on X11Exception catch (e) {
      throw CompositorException('gamescope: ${e.message}');
    }
    Log.gamescope.info('primary X11 session open');
    final secondary = await _openSecondary();
    return GamescopeCompositor(
      x11: primary,
      applicationSessions: [?secondary],
      launcherPid: _launcherPid,
    );
  }

  /// Le launcher fonctionne sans le second Xwayland.
  Future<X11Session?> _openSecondary() async {
    final display = nextXwaylandDisplay(_environment, _socketExists);
    if (display == null) return null;
    try {
      final session = await _open(display: display);
      Log.gamescope.info('secondary Xwayland open: $display');
      return session;
    } on Exception catch (e, st) {
      Log.gamescope.warning('Secondary Xwayland $display unavailable.', e, st);
      return null;
    }
  }
}

bool _exists(String path) =>
    FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;
