// Où trouver la socket IPC de Sway.

import 'dart:io';

/// Socket annoncée par [environment], sinon première socket Sway trouvée sous
/// `XDG_RUNTIME_DIR` puis [runUserRoot]. Null si aucune.
String? resolveSwaySocketPath(
  Map<String, String> environment, {
  String runUserRoot = '/run/user',
}) {
  final announced = environment['SWAYSOCK'] ?? environment['I3SOCK'];
  if (announced != null &&
      announced.isNotEmpty &&
      File(announced).existsSync()) {
    return announced;
  }
  final runtime = environment['XDG_RUNTIME_DIR'];
  return [
    if (runtime != null && runtime.isNotEmpty) runtime,
    ..._list(runUserRoot).whereType<Directory>().map((dir) => dir.path),
  ].map(_socketIn).nonNulls.firstOrNull;
}

String? _socketIn(String directory) {
  for (final entry in _list(directory)) {
    final name = entry.path.split('/').last;
    if (name.startsWith('sway-ipc.') && name.endsWith('.sock')) {
      return entry.path;
    }
  }
  return null;
}

/// Contenu de [directory], vide s'il est absent ou interdit.
List<FileSystemEntity> _list(String directory) {
  try {
    return Directory(directory).listSync();
  } on FileSystemException {
    return const [];
  }
}
