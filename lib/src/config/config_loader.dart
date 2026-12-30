// Layer 3 — config loading & persistence (§10).
//
// Resolves ~/.config/{appName}/config.toml (honouring $XDG_CONFIG_HOME),
// parses it into a [LauncherConfig], and provides both full atomic save and
// targeted line-preserving updates. [changes] reports edits made outside the
// launcher (editor, `sed -i` over SSH) so the config can be reloaded live.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';
import 'package:toml/toml.dart';

class ConfigLoader {
  ConfigLoader({this.appName = 'switch-launcher', String? explicitPath})
    : _explicitPath = explicitPath;

  /// Nom du sous-dossier sous ~/.config/ (ex: "switch-launcher" ou injecté via settings).
  final String appName;
  final String? _explicitPath;

  static const String fileName = 'config.toml';

  /// Watches a directory: `Directory.watch` (inotify, ReadDirectoryChangesW,
  /// FSEvents). Replaced in tests so none of them watches the disk.
  static Stream<FileSystemEvent> Function(Directory directory) watchDirectory =
      (directory) => directory.watch();

  /// Text last read or written by this loader: a change event whose file
  /// still holds it is the launcher's own write, not an outside edit.
  String? _lastText;

  /// The file on disk could not be read or parsed: [save] keeps a copy of it
  /// before replacing it.
  bool _damaged = false;

  /// Chemin résolu vers ~/.config/{appName}/config.toml (ou $XDG_CONFIG_HOME/{appName}/config.toml).
  String get configPath {
    final explicit = _explicitPath;
    if (explicit != null) return explicit;

    final env = Platform.environment;
    final home = env['HOME'] ?? Directory.current.path;
    final xdgConfig = env['XDG_CONFIG_HOME'];
    final base = (xdgConfig != null && xdgConfig.isNotEmpty)
        ? xdgConfig
        : p.join(home.isEmpty ? '/' : home, '.config');

    return p.join(base, appName, fileName);
  }

  /// Le texte de [file], ou null s'il n'existe pas. Avec [writeText],
  /// remplacé par les tests en temps virtuel, où le disque ne répond pas.
  @protected
  Future<String?> readText(File file) async =>
      await file.exists() ? file.readAsString() : null;

  /// [action] sur le disque, un refus traduit en [StoreException].
  Future<T> _onDisk<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on FileSystemException catch (e) {
      throw StoreException('$configPath: ${e.osError?.message ?? e.message}');
    }
  }

  /// Charge et parse le fichier ~/.config/{appName}/config.toml. Lève
  /// [StoreException] s'il est absent ou illisible.
  Future<LauncherConfig> load() => _onDisk(_load);

  Future<LauncherConfig> _load() async {
    final file = File(configPath);
    _damaged = true;
    final text = await readText(file);
    if (text == null) {
      _damaged = false;
      Log.config.warning('config not found: $configPath');
      throw FileSystemException('Config file not found', configPath);
    }
    _lastText = text;
    return _parse(text);
  }

  LauncherConfig _parse(String text) {
    _damaged = true;
    final doc = TomlDocument.parse(text).toMap();
    final config = LauncherConfig.fromMap(doc);
    _damaged = false;
    Log.config.info(
      'config loaded: $configPath (${config.sections.length} sections)',
    );
    return config;
  }

  /// Reloads the file if its text differs from what this loader last read or
  /// wrote; null when it does not (the launcher's own save). A text that does
  /// not parse throws, and is remembered so it is reported once.
  Future<LauncherConfig?> loadIfChanged() => _onDisk(_loadIfChanged);

  Future<LauncherConfig?> _loadIfChanged() async {
    final text = await readText(File(configPath));
    if (text == null || text == _lastText) return null;
    _lastText = text;
    return _parse(text);
  }

  /// Fires when something touches `config.toml`: its folder is watched, as an
  /// atomic save replaces the file rather than writing into it.
  Stream<void> changes() {
    final file = File(configPath);
    final name = _baseName(file.path);
    return watchDirectory(file.parent)
        .where(
          (event) =>
              _baseName(event.path) == name ||
              (event is FileSystemMoveEvent &&
                  event.destination != null &&
                  _baseName(event.destination!) == name),
        )
        .map((_) {});
  }

  static String _baseName(String path) =>
      path.split(Platform.pathSeparator).last.split('/').last;

  /// Écrit l'intégralité de la configuration [config] en TOML dans ~/.config/{appName}/config.toml.
  /// L'écriture est atomique (fichier temporaire + rename POSIX). Un fichier
  /// illisible est d'abord copié dans `config.toml.invalid` ; si la copie
  /// échoue, rien n'est écrit. Lève [StoreException].
  Future<void> save(LauncherConfig config) => _onDisk(() => _save(config));

  Future<void> _save(LauncherConfig config) async {
    final tomlString = TomlDocument.fromMap(config.toMap()).toString();
    final file = File(configPath);
    if (_damaged && await file.exists()) {
      final copy = await file.copy('$configPath.invalid');
      Log.config.warning('invalid config kept as ${copy.path}');
    }
    await _atomicWrite(file, tomlString);
    _damaged = false;
    Log.config.info('config saved: $configPath');
  }

  /// Écrit le contenu par défaut au premier lancement si aucun fichier n'existe.
  /// Lève [StoreException].
  Future<bool> seedIfMissing(String content) =>
      _onDisk(() => _seedIfMissing(content));

  Future<bool> _seedIfMissing(String content) async {
    final file = File(configPath);
    if (await file.exists()) return false;
    await _atomicWrite(file, content);
    Log.config.info('default config written: $configPath');
    return true;
  }

  /// Met à jour uniquement la ligne `guide_binding` sous `[settings]`
  /// pour préserver les commentaires et le formatage manuel de l'utilisateur.
  /// Lève [StoreException].
  Future<void> saveGuideBinding(String encoded) =>
      _onDisk(() => _saveGuideBinding(encoded));

  Future<void> _saveGuideBinding(String encoded) async {
    final file = File(configPath);
    final lines = await file.exists()
        ? await file.readAsLines()
        : <String>['[settings]'];

    var inSettings = false;
    var replaced = false;
    final guideRegex = RegExp(r'^\s*guide_binding\s*=');

    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
        inSettings = (trimmed == '[settings]');
        continue;
      }

      if (inSettings && guideRegex.hasMatch(lines[i])) {
        lines[i] = 'guide_binding = "$encoded"';
        replaced = true;
        break;
      }
    }

    if (!replaced) {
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

    await _atomicWrite(file, '${lines.join('\n')}\n');
    Log.config.info('guide_binding saved: $configPath');
  }

  /// Écriture atomique sécurisée :
  /// 1. Écrit dans un fichier temporaire `config.toml.tmp.PID_TIMESTAMP`
  /// 2. Force l'écriture disque physique (flush: true)
  /// 3. Remplace la cible via l'appel système renameat(2) (atomique sur Linux)
  Future<void> _atomicWrite(File target, String content) async {
    await writeText(target, content);
    _lastText = content;
  }

  /// L'écriture de [_atomicWrite] sur le disque.
  @protected
  Future<void> writeText(File target, String content) async {
    await target.parent.create(recursive: true);
    final tmpPath =
        '${target.path}.tmp.${pid}_${DateTime.now().microsecondsSinceEpoch}';
    final tmpFile = File(tmpPath);

    try {
      await tmpFile.writeAsString(content, flush: true);
      await tmpFile.rename(target.path);
    } catch (_) {
      try {
        if (await tmpFile.exists()) await tmpFile.delete();
      } catch (_) {}
      rethrow;
    }
  }
}
