// Overlay de performance Linux : mangoapp relit le fichier de configuration
// désigné par `$MANGOHUD_CONFIGFILE` (« no_display » = caché). Le chemin et
// l'accès disque sont injectés ; la traduction vers le contrat est pure.

import 'dart:io';

import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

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

class LinuxPerfOverlay implements PerfOverlayPort {
  LinuxPerfOverlay({
    required this.configPath,
    PerfFileWriter? writer,
    PerfFileReader? reader,
  }) : _write = writer ?? writePerfFile,
       _read = reader ?? readPerfFile;

  /// Null hors session gamescope (variable absente).
  final String? configPath;
  final PerfFileWriter _write;
  final PerfFileReader _read;

  /// Contenu écrit pour chaque niveau.
  static String contentFor(PerfOverlayLevel level) => switch (level) {
    PerfOverlayLevel.off => 'no_display\n',
    PerfOverlayLevel.fps => 'fps\n',
    PerfOverlayLevel.compact => 'fps\nframetime\ngpu_stats\ncpu_stats\n',
    PerfOverlayLevel.detail =>
      'fps\nframetime\nframe_timing\ngpu_stats\ngpu_temp\ngpu_power\n'
          'cpu_stats\ncpu_temp\ncpu_power\nram\nvram\n',
  };

  static PerfOverlayLevel parse(String content) {
    final keys = content
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('#'))
        .toSet();
    if (keys.contains('no_display')) return PerfOverlayLevel.off;
    if (keys.contains('frame_timing') || keys.contains('ram')) {
      return PerfOverlayLevel.detail;
    }
    if (keys.contains('gpu_stats') || keys.contains('cpu_stats')) {
      return PerfOverlayLevel.compact;
    }
    return PerfOverlayLevel.fps;
  }

  @override
  bool get isAvailable => configPath != null;

  @override
  Future<PerfOverlayLevel?> read() async {
    final path = configPath;
    if (path == null) return null;
    try {
      final content = await _read(path);
      return content == null ? null : parse(content);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> set(PerfOverlayLevel level) async {
    final path = configPath;
    if (path == null) {
      throw const PerfOverlayException('No overlay configuration file');
    }
    try {
      await _write(path, contentFor(level));
    } on Object catch (e) {
      Log.perf.warning('perf overlay $level failed (config $path)', e);
      throw PerfOverlayException('$e');
    }
  }
}
