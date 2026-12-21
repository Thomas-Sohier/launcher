// Implémentation Sway de [CompositorPort] : traduit les intentions du cycle de
// vie en commandes IPC Sway. Seul endroit qui connaît les workspaces et la
// syntaxe `[con_id=…]`.

import 'package:logging/logging.dart' show Level;
import 'package:switch_launcher/src/lifecycle/ports/compositor_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/sway/sway_ipc.dart';
import 'package:switch_launcher/src/sway/sway_tree.dart';

/// Placement des fenêtres sous Sway (relu à chaque commande : réglages vivants).
class SwayLayout {
  const SwayLayout({
    required this.launcherWorkspace,
    required this.appWorkspace,
    required this.launcherAppId,
  });

  final int launcherWorkspace;
  final int appWorkspace;
  final String launcherAppId;
}

class SwayCompositor implements CompositorPort {
  SwayCompositor({required SwayIpc ipc, required SwayLayout Function() layout})
    : _ipc = ipc,
      _layout = layout;

  final SwayIpc _ipc;
  final SwayLayout Function() _layout;

  @override
  Stream<CompositorWindowEvent> get onWindow => _ipc.onWindow
      .map((e) {
        final id = e.conId;
        final change = switch (e.change) {
          'new' => CompositorWindowChange.opened,
          'focus' => CompositorWindowChange.focused,
          'close' => CompositorWindowChange.closed,
          _ => null,
        };
        if (id == null || change == null) return null;
        Log.sway.log(
          change == CompositorWindowChange.focused ? Level.FINE : Level.INFO,
          'window ${e.change}: con_id=$id pid=${e.pid} app_id=${e.appId}',
        );
        return CompositorWindowEvent(change, _translate(id, e));
      })
      .where((e) => e != null)
      .cast<CompositorWindowEvent>();

  @override
  Future<CompositorWindow?> findWindow(Set<int> pids) => _guard(() async {
    final node = findSwayWindow(await _ipc.getTree(), pids);
    final window = node == null ? null : SwayWindowEvent('', node);
    final id = window?.conId;
    return window == null || id == null ? null : _translate(id, window);
  });

  @override
  Future<void> presentApplication(int windowId, {required bool fullscreen}) {
    final ws = _layout().appWorkspace;
    // Batch IPC atomique : déplacement + plein écran + workspace + focus.
    return _run([
      '[con_id=$windowId] move to workspace number $ws',
      if (fullscreen) '[con_id=$windowId] fullscreen enable',
      'workspace number $ws',
      '[con_id=$windowId] focus',
    ]);
  }

  /// La fenêtre rejoint le workspace de l'application sans changer de
  /// workspace : si le Guide est ouvert, le launcher reste affiché.
  @override
  Future<void> adoptApplicationWindow(int windowId) => _run([
    '[con_id=$windowId] move to workspace number ${_layout().appWorkspace}',
  ]);

  @override
  Future<void> showApplication(int? windowId) => _run([
    'workspace number ${_layout().appWorkspace}',
    if (windowId != null) '[con_id=$windowId] focus',
  ]);

  @override
  Future<void> showLauncher() {
    final layout = _layout();
    final appId = layout.launcherAppId
        .replaceAll(r'\', r'\\')
        .replaceAll('"', r'\"');
    return _run([
      'workspace number ${layout.launcherWorkspace}',
      '[app_id="$appId"] focus',
    ]);
  }

  @override
  Future<void> wakeDisplay() => _guard(() async {
    if (!await _ipc.runCommand('output * dpms on')) {
      await _ipc.runCommand('output * power on');
    }
  });

  @override
  Future<void> close() => _ipc.close();

  Future<void> _run(List<String> commands) => _guard(() async {
    final command = commands.join('; ');
    if (!await _ipc.runCommand(command)) {
      throw CompositorException('Sway command failed: $command');
    }
  });

  /// Une panne de l'IPC (socket fermée, délai, réponse illisible) ne sort
  /// d'ici qu'en [CompositorException].
  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on CompositorException {
      rethrow;
    } on Exception catch (e) {
      throw CompositorException('Sway: $e');
    }
  }

  static CompositorWindow _translate(int id, SwayWindowEvent source) =>
      CompositorWindow(
        id: id,
        pid: source.pid,
        appId: source.appId,
        windowClass: source.windowClass,
      );
}
