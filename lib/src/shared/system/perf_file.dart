// Shared file read/write helpers for performance configuration files
// (MangoHud, RADV VRS, gamescope cmdline).

import 'dart:io';

typedef PerfFileWriter = Future<void> Function(String path, String content);
typedef PerfFileReader = Future<String?> Function(String path);

Future<void> writePerfFile(String path, String content) =>
    File(path).writeAsString(content, flush: true);

Future<String?> readPerfFile(String path) async {
  try {
    return await File(path).readAsString();
  } on FileSystemException {
    return null;
  }
}
