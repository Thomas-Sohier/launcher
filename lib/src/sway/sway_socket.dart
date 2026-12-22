// Où trouver la socket IPC de Sway.

import 'dart:io';

/// Socket annoncée par [environment], sinon première socket Sway trouvée sous
/// `XDG_RUNTIME_DIR` puis [runUserRoot]. Null si aucune.
Future<String?> resolveSwaySocketPath(
  Map<String, String> environment, {
  String runUserRoot = '/run/user',
}) async {
  final announced = environment['SWAYSOCK'] ?? environment['I3SOCK'];
  if (announced != null &&
      announced.isNotEmpty &&
      await File(announced).exists()) {
    return announced;
  }
  final runtime = environment['XDG_RUNTIME_DIR'];
  if (runtime != null && runtime.isNotEmpty) {
    if (await _socketIn(runtime) case final socket?) return socket;
  }
  for (final user in (await _list(runUserRoot)).whereType<Directory>()) {
    if (await _socketIn(user.path) case final socket?) return socket;
  }
  return null;
}

Future<String?> _socketIn(String directory) async {
  for (final entry in await _list(directory)) {
    final name = entry.path.split('/').last;
    if (name.startsWith('sway-ipc.') && name.endsWith('.sock')) {
      return entry.path;
    }
  }
  return null;
}

/// Contenu de [directory], vide s'il est absent ou interdit.
Future<List<FileSystemEntity>> _list(String directory) async {
  try {
    return await Directory(directory).list().toList();
  } on FileSystemException {
    return const [];
  }
}
