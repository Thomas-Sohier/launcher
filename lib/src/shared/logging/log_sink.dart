// Destinations du journal. Un sink reçoit des lignes déjà formatées ; c'est
// l'effet de bord injectable (les tests passent un sink mémoire ou un dossier
// temporaire, jamais le vrai `$XDG_STATE_HOME`).

import 'dart:io';

abstract interface class LogSink {
  void write(String line);

  Future<void> close();
}

/// stderr : repris par journalctl dans la session gamescope.
final class StderrLogSink implements LogSink {
  const StderrLogSink();

  @override
  void write(String line) {
    try {
      stderr.writeln(line);
    } on Object {
      // stderr fermé : le journal ne doit jamais faire tomber l'appli.
    }
  }

  @override
  Future<void> close() async {}
}

/// Fichier avec rotation simple : au-delà de [maxBytes], `<path>` devient
/// `<path>.1` (l'ancien `.1` est écrasé) et un fichier neuf est ouvert.
/// Écriture synchrone en ajout : la dernière ligne survit à un SIGKILL.
final class RotatingFileLogSink implements LogSink {
  RotatingFileLogSink({required this.path, this.maxBytes = 1024 * 1024});

  final String path;
  final int maxBytes;

  int? _size;
  bool _failed = false;

  @override
  void write(String line) {
    if (_failed) return;
    try {
      final file = File(path);
      var size = _size;
      if (size == null) {
        file.parent.createSync(recursive: true);
        size = file.existsSync() ? file.lengthSync() : 0;
      }
      final bytes = line.length + 1;
      if (size > 0 && size + bytes > maxBytes) {
        file.renameSync('$path.1');
        size = 0;
      }
      file.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
      _size = size + bytes;
    } on Object catch (e) {
      // Un seul avertissement : on ne boucle pas sur un disque plein ou en
      // lecture seule, stderr reste disponible.
      _failed = true;
      const StderrLogSink().write('log file disabled ($path): $e');
    }
  }

  @override
  Future<void> close() async {}
}

/// `$XDG_STATE_HOME/switch-launcher/launcher.log`, repli
/// `~/.local/state/switch-launcher/launcher.log`.
String defaultLogFilePath(Map<String, String> env) {
  final home = env['HOME'] ?? Directory.current.path;
  final state = env['XDG_STATE_HOME'];
  final base = state != null && state.isNotEmpty ? state : '$home/.local/state';
  return '$base/switch-launcher/launcher.log';
}
