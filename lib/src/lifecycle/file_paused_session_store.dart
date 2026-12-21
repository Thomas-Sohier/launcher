import 'dart:convert';
import 'dart:io';

import 'lifecycle_ports.dart';

/// Stockage fichier de la session pausée, derrière [PausedSessionStore].
class FilePausedSessionStore implements PausedSessionStore {
  FilePausedSessionStore({String? path}) : _file = File(path ?? _defaultPath());

  final File _file;

  static String _defaultPath() {
    final runtime = Platform.environment['XDG_RUNTIME_DIR'] ?? '/tmp';
    return '$runtime/switch-launcher/active.json';
  }

  @override
  Future<PausedSessionRecord?> read() async {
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
    return PausedSessionRecord(
      pid: pid,
      pgid: pgid,
      startTimeTicks: startTimeTicks as int?,
      tree: raw['tree'] == true,
    );
  }

  @override
  Future<void> write(PausedSessionRecord record) async {
    await _file.parent.create(recursive: true);
    final temporary = File(
      '${_file.path}.tmp.${pid}_${DateTime.now().microsecondsSinceEpoch}',
    );
    await temporary.writeAsString(
      jsonEncode({
        'pid': record.pid,
        'pgid': record.pgid,
        if (record.startTimeTicks != null)
          'start_time_ticks': record.startTimeTicks,
        if (record.tree) 'tree': true,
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
