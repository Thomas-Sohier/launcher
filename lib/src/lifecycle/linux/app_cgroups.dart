// Le cgroup d'une application (§6.1) : le noyau sait qui en fait partie, gèle
// et tue tout d'un coup, là où des signaux visent les processus un par un.
//
// Chaque application lancée est déplacée après son démarrage dans un scope
// systemd à elle. Une application Flatpak a déjà le sien. Sans cgroup (pas de
// systemd, cgroup v1), les appelants s'en tiennent aux signaux.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/lifecycle/linux/proc_fs.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

const _oneMiB = 1 << 20;
const _oneGiB = 1 << 30;
const _minTotalRamForMemoryHighBytes = 6 * _oneGiB;
const _minMemoryHighFloorBytes = 4 * _oneGiB;

/// Computes the automatic `MemoryHigh` limit for a game scope from the host's
/// total RAM, leaving ~15% headroom for the OS, compositor and launcher.
///
/// Returns `null` when [totalRamBytes] is unknown or below 6 GiB (tiny VMs /
/// low-memory devices). Otherwise returns 85% of [totalRamBytes], aligned down
/// to 1 MiB, with a 4 GiB floor.
int? computeGameMemoryHighBytes(int? totalRamBytes) {
  if (totalRamBytes == null || totalRamBytes < _minTotalRamForMemoryHighBytes) {
    return null;
  }
  final target = (totalRamBytes * 0.85).round();
  final aligned = target & ~(_oneMiB - 1);
  return math.max(_minMemoryHighFloorBytes, aligned);
}

/// Reads `MemTotal` from `/proc/meminfo` in bytes, or `null` when unreadable.
Future<int?> readSystemTotalRamBytes({String path = '/proc/meminfo'}) async {
  try {
    final lines = await File(path).readAsLines();
    for (final line in lines) {
      if (!line.startsWith('MemTotal:')) continue;
      final parts = line
          .substring('MemTotal:'.length)
          .trim()
          .split(RegExp(r'\s+'));
      final kb = parts.isEmpty ? null : int.tryParse(parts.first);
      return kb == null ? null : kb * 1024;
    }
  } on FileSystemException {
    return null;
  }
  return null;
}

/// Creates and stops scopes: the service manager's side of an application's
/// cgroup.
abstract interface class ScopeManager {
  /// Starts the scope [unit] holding [pid]. It stops along with [boundTo].
  Future<void> create(
    String unit,
    int pid, {
    String? boundTo,
    int? memoryHighBytes,
  });

  /// Moves [pids] into [unit]. Fails as a whole when one of them is gone.
  Future<void> attach(String unit, Set<int> pids);

  /// Stops [unit] via the service manager (`StopUnit`).
  Future<void> stop(String unit);
}

class AppCgroups {
  AppCgroups({
    required ProcFs proc,
    ScopeManager? scopes,
    String root = '/sys/fs/cgroup',
    int? launcherPid,
    Future<int?> Function()? readTotalRamBytes,
  }) : _proc = proc,
       _scopes = scopes,
       _root = root,
       _launcherPid = launcherPid ?? pid,
       _readTotalRamBytes = readTotalRamBytes ?? readSystemTotalRamBytes;

  static const _prefix = 'switch_launcher-game-';
  static final _ownScope = RegExp(
    '^(${RegExp.escape(_prefix)}|app-flatpak-).+\\.scope\$',
  );
  static final _managedScope = RegExp('^${RegExp.escape(_prefix)}.+\\.scope\$');
  static final _unsafeUnitChars = RegExp(r'[^A-Za-z0-9_-]');

  final ProcFs _proc;
  final ScopeManager? _scopes;
  final String _root;
  final int _launcherPid;
  final Future<int?> Function() _readTotalRamBytes;

  Future<int?>? _totalRamFuture;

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

  /// The systemd unit name of [group] when owned by the launcher
  /// (`switch_launcher-game-*.scope`), or `null` for foreign scopes (e.g.
  /// `app-flatpak-*.scope`).
  String? ownUnitName(String group) {
    for (final part in group.split('/')) {
      if (_managedScope.hasMatch(part)) return part;
    }
    return null;
  }

  /// Stops [group] via systemd `StopUnit` when owned by the launcher.
  Future<bool> stopUnit(String group) async {
    final scopes = _scopes;
    if (scopes == null) return false;
    final unit = ownUnitName(group);
    if (unit == null) return false;
    try {
      await scopes.stop(unit);
      Log.process.info('stopped unit $unit via systemd');
      return true;
    } catch (e) {
      Log.process.warning('cannot stop unit $unit via systemd', e);
      return false;
    }
  }

  /// Valid systemd scope unit name for a synchronous launch of [appId].
  String unitNameForLaunch(String appId, int nonce) {
    var sanitized = appId.replaceAll(_unsafeUnitChars, '_');
    if (sanitized.length > 32) {
      sanitized = sanitized.substring(0, 32);
    }
    if (sanitized.isEmpty) sanitized = 'app';
    return '$_prefix$sanitized-$nonce.scope';
  }

  /// Automatic `MemoryHigh` limit for a game scope, cached after the first
  /// `/proc/meminfo` read.
  Future<int?> memoryHighBytes() async {
    final total = await (_totalRamFuture ??= _readTotalRamBytes());
    return computeGameMemoryHighBytes(total);
  }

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
      await scopes.create(
        unit,
        scope.id,
        boundTo: launcherUnit(),
        memoryHighBytes: await memoryHighBytes(),
      );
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
  String? launcherUnit() {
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

  /// Cleans up any leftover `switch_launcher-game-*.scope` cgroups left behind
  /// by a previous launcher instance (e.g. after a crash or compositor
  /// restart), so orphan processes never hold single-instance locks or
  /// resources. Returns the number of orphan scopes cleaned up.
  Future<int> cleanupOrphanScopes() async {
    final launcherPath = _proc.cgroup(_launcherPid);
    if (launcherPath == null) return 0;
    final parts = launcherPath.split('/');
    final manager = parts.indexWhere(
      (part) => part.startsWith('user@') && part.endsWith('.service'),
    );
    if (manager < 0) return 0;

    final userRel = parts.take(manager + 1).join('/');
    final searchDirs = <Directory>[
      Directory(p.join(_root, _relativeCgroup(userRel))),
      Directory(p.join(_root, _relativeCgroup(userRel), 'app.slice')),
    ];

    var cleaned = 0;
    final visited = <String>{};
    for (final dir in searchDirs) {
      List<FileSystemEntity> children;
      try {
        if (!dir.existsSync()) continue;
        children = dir.listSync(followLinks: false);
      } on FileSystemException {
        continue;
      }
      for (final entity in children) {
        if (entity is! Directory) continue;
        final name = p.basename(entity.path);
        if (!_managedScope.hasMatch(name)) continue;
        final rel = p.relative(entity.path, from: _root);
        final group = '/$rel';
        if (!visited.add(group)) continue;
        if ('$launcherPath/'.startsWith('$group/')) continue;
        if (members(group).isEmpty) continue;

        thaw(group);
        final stopped = await stopUnit(group);
        if (!stopped || members(group).isNotEmpty) {
          kill(group);
        }
        Log.process.info('cleaned up orphan game scope: $name');
        cleaned++;
      }
    }
    return cleaned;
  }
}
