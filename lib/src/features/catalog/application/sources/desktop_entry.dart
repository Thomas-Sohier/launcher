// freedesktop `.desktop` files: parsing, visibility rules, `Exec`
// tokenisation and icon lookup. Shared by the Flatpak and desktop sources.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/games/application/file_system_game_library.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';

class DesktopEntry {
  const DesktopEntry({
    required this.name,
    required this.argv,
    this.icon,
    this.path,
  });

  final String name;

  /// `Exec` split like the spec says, field codes removed. Never run through
  /// a shell.
  final List<String> argv;
  final String? icon;
  final String? path;

  /// Parses the `[Desktop Entry]` group of [text]. Null when the entry must
  /// not be listed: not an Application, `NoDisplay`, `Hidden`, `Terminal`,
  /// hidden for [desktops] (`OnlyShowIn` / `NotShowIn`), or without a usable
  /// `Name` or `Exec`.
  static DesktopEntry? parse(String text, {List<String> desktops = const []}) {
    final keys = <String, String>{};
    var inGroup = false;
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      if (line.startsWith('[')) {
        inGroup = line == '[Desktop Entry]';
        continue;
      }
      if (!inGroup) continue;
      final eq = line.indexOf('=');
      if (eq <= 0) continue;
      // Localised keys (`Name[fr]`) are ignored: the plain key is the
      // fallback every file carries.
      final key = line.substring(0, eq).trim();
      if (key.contains('[')) continue;
      keys.putIfAbsent(key, () => _unescape(line.substring(eq + 1).trim()));
    }
    bool flag(String key) => keys[key] == 'true';
    List<String> list(String key) => (keys[key] ?? '')
        .split(';')
        .where((value) => value.isNotEmpty)
        .toList(growable: false);

    if ((keys['Type'] ?? 'Application') != 'Application') return null;
    if (flag('NoDisplay') || flag('Hidden') || flag('Terminal')) return null;
    final only = list('OnlyShowIn');
    if (only.isNotEmpty && !only.any(desktops.contains)) return null;
    if (list('NotShowIn').any(desktops.contains)) return null;
    final name = keys['Name'];
    final exec = keys['Exec'];
    if (name == null || name.isEmpty || exec == null) return null;
    final argv = tokenizeExec(exec);
    if (argv.isEmpty) return null;
    final path = keys['Path'];
    return DesktopEntry(
      name: name,
      argv: argv,
      icon: keys['Icon'],
      path: path == null || path.isEmpty ? null : path,
    );
  }

  static String _unescape(String value) {
    if (!value.contains(r'\')) return value;
    final out = StringBuffer();
    for (var i = 0; i < value.length; i++) {
      if (value[i] == r'\' && i + 1 < value.length) {
        i++;
        out.write(switch (value[i]) {
          's' => ' ',
          'n' => '\n',
          't' => '\t',
          'r' => '\r',
          _ => value[i],
        });
      } else {
        out.write(value[i]);
      }
    }
    return out.toString();
  }
}

/// Splits an `Exec` value like the freedesktop spec: double quotes group
/// (inside them `\"`, `` \` ``, `\$` and `\\` are escapes), spaces separate,
/// field codes (`%f %u %F %U %i %c %k` and the deprecated ones) vanish and
/// `%%` is a literal `%`. A token reduced to nothing by a removed code is
/// dropped.
List<String> tokenizeExec(String exec) {
  final tokens = <String>[];
  final current = StringBuffer();
  var started = false;
  var quoted = false;
  var explicit = false; // a pair of quotes keeps even an empty argument
  void flush() {
    if (started && (current.isNotEmpty || explicit)) {
      tokens.add(current.toString());
    }
    current.clear();
    started = false;
    explicit = false;
  }

  for (var i = 0; i < exec.length; i++) {
    final c = exec[i];
    if (quoted) {
      if (c == '"') {
        quoted = false;
      } else if (c == r'\' &&
          i + 1 < exec.length &&
          '"`\$\\'.contains(exec[i + 1])) {
        current.write(exec[++i]);
      } else if (c == '%' && i + 1 < exec.length) {
        i = _field(exec, i, current);
      } else {
        current.write(c);
      }
    } else if (c == '"') {
      quoted = true;
      started = true;
      explicit = true;
    } else if (c == ' ' || c == '\t') {
      flush();
    } else if (c == '%' && i + 1 < exec.length) {
      started = true;
      i = _field(exec, i, current);
    } else {
      started = true;
      current.write(c);
    }
  }
  flush();
  return tokens;
}

/// Handles the `%x` at [i]; returns the index of its last character.
int _field(String exec, int i, StringBuffer out) {
  if (exec[i + 1] == '%') out.write('%');
  return i + 1;
}

/// Finds the icon an entry names: an absolute path, or a PNG/JPEG in the
/// hicolor theme (largest size first) or `pixmaps`. SVG is not displayable by
/// the tiles, so a theme holding only SVG gives no icon.
class IconResolver {
  const IconResolver(this.dataDirs);

  final List<String> dataDirs;

  static const _extensions = ['.png', '.jpg', '.jpeg', '.webp'];

  Future<GameArtwork?> resolve(String? icon) async {
    final path = await find(icon);
    return path == null ? null : _read(path);
  }

  /// The file [resolve] would read, or null.
  Future<String?> find(String? icon) async {
    if (icon == null || icon.isEmpty) return null;
    if (p.posix.isAbsolute(icon) || p.isAbsolute(icon)) {
      return await _read(icon) == null ? null : icon;
    }
    for (final dir in dataDirs) {
      final found = await _inTheme(p.join(dir, 'icons', 'hicolor'), icon);
      if (found != null) return found;
    }
    for (final dir in dataDirs) {
      for (final extension in _extensions) {
        final path = p.join(dir, 'pixmaps', '$icon$extension');
        if (await _read(path) != null) return path;
      }
    }
    return null;
  }

  Future<String?> _inTheme(String theme, String icon) async {
    final sizes = <(int, String)>[];
    try {
      await for (final entity in Directory(theme).list(followLinks: false)) {
        if (entity is! Directory) continue;
        final size = int.tryParse(p.basename(entity.path).split('x').first);
        if (size != null) sizes.add((size, entity.path));
      }
    } on FileSystemException {
      return null;
    }
    sizes.sort((a, b) => b.$1.compareTo(a.$1));
    for (final (_, dir) in sizes) {
      for (final extension in _extensions) {
        final path = p.join(dir, 'apps', '$icon$extension');
        if (await _read(path) != null) return path;
      }
    }
    return null;
  }

  Future<GameArtwork?> _read(String path) async {
    final bytes = await FileSystemGameLibrary.readImage(path);
    return bytes == null ? null : GameArtwork(bytes);
  }
}
