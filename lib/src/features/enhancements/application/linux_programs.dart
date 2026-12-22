// Where the Linux backends look for what they need: programs of the `PATH`,
// Vulkan layers of Flatpak. Files only, no process started.

import 'dart:io';

import 'package:path/path.dart' as p;

bool isFile(String path) => File(path).existsSync();

/// Full path of the program [name]: the `PATH`, after [first].
String? findProgram(
  String name,
  Map<String, String> environment,
  bool Function(String path) exists, {
  List<String> first = const [],
}) => [
  ...first,
  ...?environment['PATH']?.split(':').where((dir) => dir.isNotEmpty),
].map((dir) => p.join(dir, name)).where(exists).firstOrNull;

/// The Flatpak installations of the machine and of the player.
class FlatpakInstallations {
  const FlatpakInstallations(this.roots);

  FlatpakInstallations.of(Map<String, String> environment)
    : roots = [
        if (environment['XDG_DATA_HOME'] case final data? when data.isNotEmpty)
          p.join(data, 'flatpak')
        else if (environment['HOME'] case final home?)
          p.join(home, '.local', 'share', 'flatpak'),
        '/var/lib/flatpak',
      ];

  static const _layers = 'org.freedesktop.Platform.VulkanLayer';

  final List<String> roots;

  /// Installed versions of the Vulkan layer [name].
  Set<String> layerVersions(String name) => {
    for (final root in roots)
      for (final arch in _names(p.join(root, 'runtime', '$_layers.$name')))
        ..._names(p.join(root, 'runtime', '$_layers.$name', arch)),
  };

  /// Versions of a Vulkan layer that [appId] loads: those its runtime names.
  Set<String> layerVersionsFor(String appId) {
    final app = _metadata(p.join('app', appId, 'current'));
    // `runtime=org.kde.Platform/x86_64/6.8`
    final runtime = app['Application']?['runtime'];
    if (runtime == null) return const {};
    final extension = _metadata(
      p.join('runtime', runtime),
    )['Extension $_layers'];
    return {
      if (runtime.startsWith('org.freedesktop.Platform/'))
        runtime.split('/').last,
      ...?extension?['version']?.split(';'),
      ...?extension?['versions']?.split(';'),
    }..remove('');
  }

  /// `metadata` of what is deployed at [ref], by group then key.
  Map<String, Map<String, String>> _metadata(String ref) {
    for (final root in roots) {
      final List<String> lines;
      try {
        lines = File(p.join(root, ref, 'active', 'metadata')).readAsLinesSync();
      } on FileSystemException {
        continue;
      }
      final groups = <String, Map<String, String>>{};
      var group = groups[''] = {};
      for (final line in lines.map((line) => line.trim())) {
        final equals = line.indexOf('=');
        if (line.startsWith('[') && line.endsWith(']')) {
          group = groups[line.substring(1, line.length - 1)] = {};
        } else if (equals > 0) {
          group[line.substring(0, equals).trim()] = line
              .substring(equals + 1)
              .trim();
        }
      }
      return groups;
    }
    return const {};
  }

  static List<String> _names(String directory) {
    try {
      return [
        for (final entry in Directory(directory).listSync())
          p.basename(entry.path),
      ];
    } on FileSystemException {
      return const [];
    }
  }
}
