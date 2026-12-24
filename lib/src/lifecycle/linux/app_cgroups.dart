// Le cgroup d'une application (§6.1) : le noyau sait qui en fait partie, gèle
// et tue tout d'un coup, là où des signaux visent les processus un par un.
//
// Chaque application lancée est déplacée après son démarrage dans un scope
// systemd à elle. Une application Flatpak a déjà le sien. Sans cgroup (pas de
// systemd, cgroup v1), les appelants s'en tiennent aux signaux.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/lifecycle/linux/proc_fs.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Creates scopes: the service manager's side of an application's cgroup.
abstract interface class ScopeManager {
  /// Starts the scope [unit] holding [pid]. It stops along with [boundTo].
  Future<void> create(String unit, int pid, {String? boundTo});

  /// Moves [pids] into [unit]. Fails as a whole when one of them is gone.
  Future<void> attach(String unit, Set<int> pids);
}

class AppCgroups {
  AppCgroups({
    required ProcFs proc,
    ScopeManager? scopes,
    String root = '/sys/fs/cgroup',
    int? launcherPid,
  }) : _proc = proc,
       _scopes = scopes,
       _root = root,
       _launcherPid = launcherPid ?? pid;

  static const _prefix = 'switch_launcher-game-';
  static final _ownScope = RegExp(
    '^(${RegExp.escape(_prefix)}|app-flatpak-).+\\.scope\$',
  );

  final ProcFs _proc;
  final ScopeManager? _scopes;
  final String _root;
  final int _launcherPid;

  /// Last cgroup seen for a root process, which may end before its children.
  final Map<int, String> _seen = {};

  /// The cgroup that holds the application rooted at [root] and nothing else,
  /// or null. Recognised by its name: a launcher started again after a crash
  /// finds the application it had frozen.
  String? of(int root) {
    final path = _proc.cgroup(root);
    if (path == null) {
      final seen = _seen[root];
      return seen != null && _exists(seen) ? seen : null;
    }
    _seen.remove(root);
    final found = _ownGroup(path, _proc.cgroup(_launcherPid));
    if (found == null || !_exists(found)) return null;
    return _seen[root] = found;
  }

  /// [of] without blocking the calling isolate, for periodic readings.
  Future<String?> ofAsync(int root) async {
    final path = await _proc.cgroupAsync(root);
    if (path == null) {
      final seen = _seen[root];
      return seen != null && await _freezer(seen).exists() ? seen : null;
    }
    _seen.remove(root);
    final found = _ownGroup(path, await _proc.cgroupAsync(_launcherPid));
    if (found == null || !await _freezer(found).exists()) return null;
    return _seen[root] = found;
  }

  /// The application's scope in [path], unless the [launcher] is in it too:
  /// whatever the names say, the launcher never freezes itself.
  static String? _ownGroup(String path, String? launcher) {
    final found = _applicationPart(path);
    if (found == null || launcher == null) return null;
    return '$launcher/'.startsWith('$found/') ? null : found;
  }

  /// [path] down to the application's scope: a program may divide its own.
  static String? _applicationPart(String path) {
    final parts = path.split('/');
    final index = parts.indexWhere(_ownScope.hasMatch);
    return index < 0 ? null : parts.take(index + 1).join('/');
  }

  static String _relativeCgroup(String group) =>
      group.startsWith('/') ? group.substring(1) : group;

  String _groupPath(String group) => p.join(_root, _relativeCgroup(group));

  File _freezer(String group) =>
      File(p.join(_groupPath(group), 'cgroup.freeze'));

  bool _exists(String group) => _freezer(group).existsSync();

  /// Every process of [group], sub-groups included.
  Set<int> members(String group) {
    final pids = <int>{};
    try {
      final directory = Directory(_groupPath(group));
      for (final entry in [
        directory,
        ...directory
            .listSync(recursive: true, followLinks: false)
            .whereType<Directory>(),
      ]) {
        pids.addAll(
          File(
            p.join(entry.path, 'cgroup.procs'),
          ).readAsLinesSync().map(int.tryParse).nonNulls,
        );
      }
    } on FileSystemException {
      // Gone, or going: what was read stands.
    }
    return pids;
  }

  bool freeze(String group) => _write(group, 'cgroup.freeze', '1');
  bool thaw(String group) => _write(group, 'cgroup.freeze', '0');

  /// Kills every process of [group], frozen or being forked (Linux 5.14).
  bool kill(String group) => _write(group, 'cgroup.kill', '1');

  bool _write(String group, String file, String value) {
    // Never created: a missing file is a kernel without the feature.
    final target = File(p.join(_groupPath(group), file));
    try {
      if (!target.existsSync()) return false;
      target.writeAsStringSync(value);
      return true;
    } on FileSystemException catch (e) {
      if (file == 'cgroup.kill' && e.osError?.errorCode == 13) {
        Log.process.fine(
          'cannot write $value to $file of $group (permission denied)',
        );
      } else {
        Log.process.warning('cannot write $value to $file of $group', e);
      }
      return false;
    }
  }

  static const _passes = 5;
  static const _passDelay = Duration(milliseconds: 20);

  /// Gives [scope] a cgroup of its own. Never fails: without one, the
  /// application is controlled by signals. Children started meanwhile follow
  /// in the next passes; later ones are born in the cgroup.
  Future<void> adopt(ProcessScope scope, int? startTimeTicks) async {
    final scopes = _scopes;
    if (scopes == null) return;
    final unit = '$_prefix${scope.id}-${startTimeTicks ?? 0}.scope';
    try {
      await scopes.create(unit, scope.id, boundTo: _launcherUnit());
      for (var pass = 0; pass < _passes; pass++) {
        final group = of(scope.id);
        if (group != null) {
          final missing = await _missing(_proc, scope, members(group));
          if (missing.isEmpty) {
            Log.process.info('$scope runs in $unit');
            return;
          }
          try {
            await scopes.attach(unit, missing);
          } catch (e) {
            // One of them just ended: the next pass counts again.
            Log.process.fine('attach to $unit: $e');
          }
        }
        await Future<void>.delayed(_passDelay);
      }
      Log.process.warning('$scope only partly moved to $unit');
    } catch (e) {
      Log.process.warning('no cgroup for $scope, signals only', e);
    }
  }

  /// Descendants count even for a group: a daemon leaves it by `setsid`.
  static Future<Set<int>> _missing(
    ProcFs proc,
    ProcessScope scope,
    Set<int> held,
  ) => Isolate.run(
    () => {
      ...proc.members(scope),
      ...proc.treeMembers(scope.id),
    }.difference(held),
  );

  /// The user unit the launcher runs in. Its end (the game session closing)
  /// must take the application along, or a frozen one would stay for ever.
  /// Null in a login session, whose end stops the user's units anyway.
  String? _launcherUnit() {
    final parts = _proc.cgroup(_launcherPid)?.split('/') ?? const [];
    final manager = parts.indexWhere(
      (part) => part.startsWith('user@') && part.endsWith('.service'),
    );
    if (manager < 0) return null;
    return parts
        .skip(manager + 1)
        .where((part) => part.endsWith('.service') || part.endsWith('.scope'))
        .firstOrNull;
  }
}
