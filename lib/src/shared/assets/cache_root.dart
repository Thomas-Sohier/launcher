import 'dart:io';

/// The launcher's own cache folder: `$XDG_CACHE_HOME/switch-launcher`, or
/// `~/.cache/switch-launcher` when the variable is unset.
String launcherCacheRoot([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  final home = env['HOME'] ?? Directory.current.path;
  final cacheHome = env['XDG_CACHE_HOME'];
  return cacheHome != null && cacheHome.isNotEmpty
      ? '$cacheHome/switch-launcher'
      : '$home/.cache/switch-launcher';
}
