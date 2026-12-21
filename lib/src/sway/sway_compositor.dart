// Implémentation Sway de [CompositorPort] : traduit les intentions du cycle de
// vie en commandes IPC Sway. Seul endroit qui connaît les workspaces et la
// syntaxe `[con_id=…]`.

import 'package:logging/logging.dart' show Level;
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/sway/sway_ipc.dart';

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
        return CompositorWindowEvent(
          change,
          _window(id, e.pid, e.appId, e.windowClass),
        );
      })
      .where((e) => e != null)
      .cast<CompositorWindowEvent>();

  @override
  Future<CompositorWindow?> findWindow(Set<int> pids) async {
    final node = SwayTree.findByPids(await _ipc.getTree(), pids);
    final id = node?['id'];
    if (node == null || id is! int) return null;
    final wp = node['window_properties'];
    return _window(
      id,
      node['pid'] as int?,
      node['app_id'] as String?,
      wp is Map ? wp['class'] as String? : null,
    );
  }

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
  Future<void> wakeDisplay() async {
    if (!await _ipc.runCommand('output * dpms on')) {
      await _ipc.runCommand('output * power on');
    }
  }

  @override
  Future<void> close() => _ipc.close();

  Future<void> _run(List<String> commands) async {
    final command = commands.join('; ');
    if (!await _ipc.runCommand(command)) {
      Log.sway.warning('Sway command rejected: $command');
      throw CompositorException('Sway command failed: $command');
    }
  }

  static CompositorWindow _window(
    int id,
    int? pid,
    String? appId,
    String? windowClass,
  ) => CompositorWindow(
    id: id,
    pid: pid,
    appId: appId,
    windowClass: windowClass,
  );
}
