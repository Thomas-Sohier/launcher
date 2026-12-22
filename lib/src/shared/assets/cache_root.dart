import 'dart:io';

import 'package:path/path.dart' as p;

/// The launcher's own cache folder: `$XDG_CACHE_HOME/switch-launcher`, or
/// `~/.cache/switch-launcher` when the variable is unset.
String launcherCacheRoot([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  final home = env['HOME'] ?? Directory.current.path;
  final cacheHome = env['XDG_CACHE_HOME'];
  return cacheHome != null && cacheHome.isNotEmpty
      ? p.join(cacheHome, 'switch-launcher')
      // An empty HOME still means the root, not a relative path.
      : p.join(home.isEmpty ? '/' : home, '.cache', 'switch-launcher');
}
