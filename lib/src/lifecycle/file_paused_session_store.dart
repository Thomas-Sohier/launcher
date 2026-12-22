import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/lifecycle/ports/paused_session_store.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';

/// Stockage fichier de la session pausée, derrière [PausedSessionStore].
class FilePausedSessionStore implements PausedSessionStore {
  FilePausedSessionStore({required String path}) : _file = File(path);

  /// Emplacement par défaut : propre à la session, effacé au redémarrage.
  factory FilePausedSessionStore.forEnvironment(
    Map<String, String> environment,
  ) {
    final runtime = environment['XDG_RUNTIME_DIR'] ?? '/tmp';
    return FilePausedSessionStore(
      // Set but empty still means the root, not a relative path.
      path: p.join(
        runtime.isEmpty ? '/' : runtime,
        'switch-launcher',
        'active.json',
      ),
    );
  }

  final File _file;

  @override
  Future<ProcessIdentity?> read() async {
    if (!await _file.exists()) return null;
    final raw = jsonDecode(await _file.readAsString());
    if (raw is! Map) throw const FormatException('Invalid paused session');
    final pid = raw['pid'];
    final pgid = raw['pgid'];
    final startTimeTicks = raw['start_time_ticks'];
    if (pid is! int ||
        pgid is! int ||
        pid <= 1 ||
        pgid <= 1 ||
        (startTimeTicks != null && startTimeTicks is! int)) {
      throw const FormatException('Invalid paused session process identity');
    }
    return ProcessIdentity(
      pid: pid,
      scope: raw['tree'] == true
          ? ProcessScope.tree(pgid)
          : ProcessScope.group(pgid),
      startTimeTicks: startTimeTicks as int?,
    );
  }

  @override
  Future<void> write(ProcessIdentity session) async {
    await _file.parent.create(recursive: true);
    final temporary = File(
      '${_file.path}.tmp.${pid}_${DateTime.now().microsecondsSinceEpoch}',
    );
    await temporary.writeAsString(
      jsonEncode({
        'pid': session.pid,
        'pgid': session.scope.id,
        if (session.startTimeTicks != null)
          'start_time_ticks': session.startTimeTicks,
        if (session.scope.isTree) 'tree': true,
      }),
      flush: true,
    );
    await temporary.rename(_file.path);
  }

  @override
  Future<void> clear() async {
    if (await _file.exists()) await _file.delete();
  }
}
