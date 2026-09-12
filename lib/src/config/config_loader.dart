// Layer 3 — config loading & persistence (§10).
//
// Resolves ~/.config/switch-launcher/config.toml, parses it into a
// [LauncherConfig], and can persist a couple of learned settings back (the
// Guide binding captured via learning mode, §7). It does *not* rewrite the
// whole file: to avoid clobbering user comments/formatting it edits only the
// `guide_binding` line, falling back to append if absent.

import 'dart:io';

import 'package:toml/toml.dart';

import 'config_model.dart';

class ConfigLoader {
  ConfigLoader({String? explicitPath}) : _explicitPath = explicitPath;

  final String? _explicitPath;

  static const String appDir = 'switch-launcher';
  static const String fileName = 'config.toml';

  /// The resolved config path (honours $XDG_CONFIG_HOME, else ~/.config).
  String get configPath {
    final explicit = _explicitPath;
    if (explicit != null) return explicit;
    final env = Platform.environment;
    final base = env['XDG_CONFIG_HOME'] ??
        '${env['HOME'] ?? Directory.current.path}/.config';
    return '$base/$appDir/$fileName';
  }

  /// Loads and parses config. Throws [FileSystemException] if missing and
  /// [FormatException] on invalid TOML/schema.
  Future<LauncherConfig> load() async {
    final file = File(configPath);
    if (!await file.exists()) {
      throw FileSystemException('Config not found', configPath);
    }
    final text = await file.readAsString();
    final doc = TomlDocument.parse(text).toMap();
    return LauncherConfig.fromMap(doc);
  }

  /// Writes [content] to the config path if no file exists yet (first-run
  /// seeding from the bundled example).
  Future<bool> seedIfMissing(String content) async {
    final file = File(configPath);
    if (await file.exists()) return false;
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
    return true;
  }

  /// Persists a newly learned Guide binding into the `[settings]` section,
  /// touching only the relevant line.
  Future<void> saveGuideBinding(String encoded) async {
    final file = File(configPath);
    final lines = await file.exists()
        ? await file.readAsLines()
        : <String>['[settings]'];

    final re = RegExp(r'^\s*guide_binding\s*=');
    var replaced = false;
    for (var i = 0; i < lines.length; i++) {
      if (re.hasMatch(lines[i])) {
        lines[i] = 'guide_binding = "$encoded"';
        replaced = true;
        break;
      }
    }
    if (!replaced) {
      // Insert right after the [settings] header, else append a section.
      final idx = lines.indexWhere((l) => l.trim() == '[settings]');
      if (idx >= 0) {
        lines.insert(idx + 1, 'guide_binding = "$encoded"');
      } else {
        lines
          ..add('')
          ..add('[settings]')
          ..add('guide_binding = "$encoded"');
      }
    }
    await file.parent.create(recursive: true);
    await file.writeAsString('${lines.join('\n')}\n');
  }
}
