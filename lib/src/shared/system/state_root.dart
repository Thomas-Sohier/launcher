import 'dart:io';

import 'package:path/path.dart' as p;

/// The launcher's own state folder: `$XDG_STATE_HOME/switch-launcher`, or
/// `~/.local/state/switch-launcher` when the variable is unset or empty.
/// Without `HOME`, [homeFallback] stands for it (the current folder by
/// default).
String launcherStateRoot(
  Map<String, String> environment, {
  String? homeFallback,
}) {
  final state = environment['XDG_STATE_HOME'];
  if (state != null && state.isNotEmpty) {
    return p.join(state, 'switch-launcher');
  }
  final home = environment['HOME'] ?? homeFallback ?? Directory.current.path;
  // An empty HOME still means the root, not a relative path.
  return p.join(
    home.isEmpty ? '/' : home,
    '.local',
    'state',
    'switch-launcher',
  );
}
