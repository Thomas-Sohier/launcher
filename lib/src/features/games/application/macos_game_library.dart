// macOS game library: a game is an `.app` bundle, listed as one entry and
// never entered (its `Contents/` holds frameworks and helper binaries).
// `open -W` starts it through LaunchServices, as the Finder does, and waits
// for it to quit so the launcher can tell when the session ends. Its icon is
// the `.icns` file named in `Info.plist`, whose PNG layers Flutter decodes.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';
import 'package:switch_launcher/src/shared/assets/image_bytes.dart';

class MacOsGameLibrary extends FileSystemGameLibrary {
  MacOsGameLibrary({Map<String, String>? environment})
    : _environment = environment ?? Platform.environment;

  final Map<String, String> _environment;

  /// The home folder, the Applications folder, then every mounted volume.
  @override
  Future<List<String>> roots() async {
    final home = _environment['HOME'];
    return [
      if (home != null && await Directory(home).exists()) home,
      if (await Directory('/Applications').exists()) '/Applications',
      if (await Directory('/Volumes').exists()) ...await subfolders('/Volumes'),
    ];
  }

  @override
  Future<bool> isGame(File file) async => false;

  @override
  bool isGameDirectory(Directory directory) =>
      p.extension(directory.path).toLowerCase() == '.app';

  /// The bundle's icon: the `.icns` named by `CFBundleIconFile`, else
  /// `AppIcon.icns`, else the first `.icns` in `Contents/Resources`.
  @override
  Future<Uint8List?> bundledArtwork(GameExecutable game) async {
    final resources = p.join(game.path, 'Contents', 'Resources');
    final named = await _iconFileName(game.path);
    final icons = [
      if (named != null) p.join(resources, named),
      p.join(resources, 'AppIcon.icns'),
      ...await _icnsFiles(resources),
    ];
    for (final path in {...icons}) {
      final file = File(path);
      try {
        if (await file.length() > maxArtworkBytes) continue;
        final png = pngFromIcns(await file.readAsBytes());
        if (png != null) return png;
      } on FileSystemException {
        continue;
      }
    }
    return null;
  }

  /// `CFBundleIconFile` from an XML `Info.plist`. Binary property lists are
  /// not parsed: the fallbacks find the icon of most bundles anyway.
  static Future<String?> _iconFileName(String bundle) async {
    final String plist;
    try {
      plist = utf8.decode(
        await File(p.join(bundle, 'Contents', 'Info.plist')).readAsBytes(),
        allowMalformed: true,
      );
    } on FileSystemException {
      return null;
    }
    final name = RegExp(
      r'<key>CFBundleIconFile</key>\s*<string>([^<]+)</string>',
    ).firstMatch(plist)?.group(1)?.trim();
    if (name == null || name.isEmpty) return null;
    return p.extension(name).isEmpty ? '$name.icns' : name;
  }

  static Future<List<String>> _icnsFiles(String resources) async {
    try {
      final icons = <String>[
        await for (final entity in Directory(resources).list())
          if (entity is File && p.extension(entity.path) == '.icns')
            entity.path,
      ];
      return icons..sort();
    } on FileSystemException {
      return const [];
    }
  }

  @override
  ApplicationLaunchSpec launchSpec(GameExecutable game) =>
      ApplicationLaunchSpec(
        executable: 'open',
        // -n: a new instance even if one is running, so -W waits for ours.
        arguments: ['-W', '-n', game.path],
        cwd: p.dirname(game.path),
      );

  @override
  String get windowsGamesLabel => 'Disabled';
}

/// The biggest PNG layer of an Apple icon file, or null when it has none.
///
/// An `.icns` is a list of `type, length, data` blocks behind an `icns`
/// header, lengths big-endian and counting their 8-byte block header. Modern
/// sizes (`ic07` to `ic14`, 128 to 1024 px) are stored as PNG; older raw or
/// JPEG 2000 layers are skipped.
@visibleForTesting
Uint8List? pngFromIcns(Uint8List bytes) {
  if (bytes.length < 8 || String.fromCharCodes(bytes, 0, 4) != 'icns') {
    return null;
  }
  final data = ByteData.sublistView(bytes);
  final end = data.getUint32(4).clamp(8, bytes.length);
  Uint8List? best;
  var offset = 8;
  while (offset + 8 <= end) {
    final length = data.getUint32(offset + 4);
    if (length < 8 || offset + length > end) break;
    final layer = Uint8List.sublistView(bytes, offset + 8, offset + length);
    if (isPng(layer) && (best == null || layer.length > best.length)) {
      best = layer;
    }
    offset += length;
  }
  // A copy, so the rest of the icon file can be released.
  return best == null ? null : Uint8List.fromList(best);
}
