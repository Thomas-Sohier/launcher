part of 'linux_app_update.dart';

mixin _LinuxAppUpdateInstall on _LinuxAppUpdateBase {
  /// The version directory the link at [linkPath] names, or null.
  static String? _linkedId(String linkPath) {
    final link = Link(linkPath);
    if (!link.existsSync()) return null;
    return p.basename(link.targetSync());
  }

  static String _versionTarget(String id) => p.join('versions', id);

  /// The running version is never deleted nor written over.
  @override
  Future<void> _activate(String root, Directory staging, String version) async {
    final versions = p.join(root, 'versions');
    final runningId = p.basename(p.dirname(_executablePath!));
    final currentLink = p.join(root, 'current');
    final previousLink = p.join(root, 'previous');
    final oldCurrent = _linkedId(currentLink);
    final oldPrevious = _linkedId(previousLink);

    var id = version;
    final existing = Directory(p.join(versions, id));
    if (existing.existsSync()) {
      if (id == runningId || id == oldCurrent) {
        id = '$version-${DateTime.now().millisecondsSinceEpoch}';
      } else {
        await existing.delete(recursive: true);
      }
    }
    final target = Directory(p.join(versions, id));
    await _renameDirectory(staging.path, target.path);

    var activated = false;
    var marked = false;
    try {
      // On disk before `current` names it.
      await _runChecked([
        'sync',
        '-f',
        target.path,
      ], failurePrefix: 'Failed to flush the update to disk');
      await _markUpdatePending(version);
      marked = true;
      // The rollback target is the version that is running: known to work.
      await _switchLink(previousLink, _versionTarget(runningId));
      await _switchLink(currentLink, _versionTarget(id));
      activated = true;
    } on AppUpdateException {
      rethrow;
    } on Object catch (e) {
      throw AppUpdateException(
        'Failed to activate new update bundle',
        cause: e,
      );
    } finally {
      if (!activated) {
        await _restoreLink(currentLink, oldCurrent);
        await _restoreLink(previousLink, oldPrevious);
        if (marked) await _deleteMarker(kUpdatePendingMarker);
        await _deleteDirQuietly(target);
      }
    }
    _installed = true;
    await _deleteMarker(kUpdateRolledBackMarker);
    try {
      await _run('sync', ['-f', root]);
    } on ProcessException catch (e) {
      Log.app.warning('update: sync failed: ${e.message}');
    }
    await _prune(versions, keep: {id, runningId});
  }

  Future<void> _restoreLink(String linkPath, String? id) async {
    try {
      if (_linkedId(linkPath) == id) return;
      if (id == null) {
        await Link(linkPath).delete();
      } else {
        await _switchLink(linkPath, _versionTarget(id));
      }
    } on FileSystemException catch (e) {
      Log.app.warning('update: could not restore $linkPath: $e');
    }
  }

  static Future<void> _prune(
    String versions, {
    required Set<String> keep,
  }) async {
    try {
      await for (final entry in Directory(versions).list(followLinks: false)) {
        if (entry is Directory && !keep.contains(p.basename(entry.path))) {
          await _deleteDirQuietly(entry);
        }
      }
    } on FileSystemException catch (e) {
      Log.app.warning('update: could not remove old versions: $e');
    }
  }

  /// Throws: without the marker there is no rollback.
  Future<void> _markUpdatePending(String version) async {
    final stateDir = _resolveStateDir();
    if (stateDir == null) {
      throw const AppUpdateException('Could not write the update marker');
    }
    try {
      await atomicWriteString(
        p.join(stateDir, kUpdatePendingMarker),
        '$version\n',
      );
    } on Object catch (e) {
      throw AppUpdateException('Could not write the update marker', cause: e);
    }
    await _deleteMarker(kBootFailuresMarker);
  }

  Future<void> _deleteMarker(String name) async {
    final stateDir = _resolveStateDir();
    if (stateDir == null) return;
    await _deleteFileQuietly(File(p.join(stateDir, name)));
  }

  @override
  Future<void> confirmBootHealthy() async {
    final stateDir = _resolveStateDir();
    if (stateDir == null || _installed) return;
    try {
      final pending = File(p.join(stateDir, kUpdatePendingMarker));
      final followsUpdate = await pending.exists();
      await _deleteFileQuietly(pending);
      await _deleteMarker(kBootFailuresMarker);
      await atomicWriteString(
        p.join(stateDir, kBootOkMarker),
        '${DateTime.now().toUtc().toIso8601String()}\n',
      );
      if (followsUpdate) await _refreshIntegration();
    } on Object catch (e) {
      Log.app.warning('update: failed to confirm healthy boot: $e');
    }
  }

  @override
  Future<String?> rolledBackVersion() async {
    final stateDir = _resolveStateDir();
    if (stateDir == null) return null;
    try {
      final file = File(p.join(stateDir, kUpdateRolledBackMarker));
      if (!await file.exists()) return null;
      final version = (await file.readAsString()).trim();
      return version.isEmpty ? null : version;
    } on Object catch (e) {
      Log.app.warning('update: could not read the rollback marker: $e');
      return null;
    }
  }

  /// Rewrites the user's session file and desktop entries from the new
  /// bundle's `share/`, only where they already exist and differ.
  Future<void> _refreshIntegration() async {
    final root = _root;
    final home = _env['HOME'];
    if (root == null || home == null || home.isEmpty) return;
    String xdg(String variable, String fallback) {
      final value = _env[variable];
      return value == null || value.isEmpty ? p.join(home, fallback) : value;
    }

    var desktopDir = p.join(home, 'Desktop');
    try {
      final result = await _run('xdg-user-dir', ['DESKTOP']);
      final path = '${result.stdout}'.trim();
      if (result.exitCode == 0 && path.isNotEmpty) desktopDir = path;
    } on ProcessException {
      // No xdg-user-dirs: the default name.
    }

    final share = p.join(p.dirname(_executablePath!), 'share');
    final targets = <(String, String)>[
      (
        'ogui-steam',
        p.join(
          xdg('XDG_CONFIG_HOME', '.config'),
          'gamescope-session-plus',
          'sessions.d',
          'ogui-steam',
        ),
      ),
      (
        'switch-launcher.desktop',
        p.join(
          xdg('XDG_DATA_HOME', p.join('.local', 'share')),
          'applications',
          'switch-launcher.desktop',
        ),
      ),
      (
        'switch-launcher.desktop',
        p.join(desktopDir, 'switch-launcher.desktop'),
      ),
    ];
    for (final (name, path) in targets) {
      try {
        final source = File(p.join(share, name));
        final target = File(path);
        if (!await source.exists() || !await target.exists()) continue;
        if (await source.readAsString() == await target.readAsString()) {
          continue;
        }
        final temp = '$path.new';
        await source.copy(temp);
        // Keeps the executable bit a trusted desktop icon needs.
        await _runChecked([
          'chmod',
          '--reference=$path',
          temp,
        ], failurePrefix: 'Failed to set permissions');
        await File(temp).rename(path);
        Log.app.info('update: refreshed $path');
      } on Object catch (e) {
        Log.app.warning('update: could not refresh $path: $e');
      }
    }
  }

  @override
  Future<void> restart() async {
    String? activeUnit;
    for (final unit in _LinuxAppUpdateBase._candidateServices) {
      final result = await _exec([
        'systemctl',
        '--user',
        'is-active',
        '--quiet',
        unit,
      ]);
      if (result.exitCode == 0) {
        activeUnit = unit;
        break;
      }
    }
    if (activeUnit == null) {
      throw const AppUpdateException(
        'No active switch-launcher user service found to restart',
      );
    }

    await _runChecked([
      'systemctl',
      '--user',
      'restart',
      activeUnit,
    ], failurePrefix: 'Failed to restart $activeUnit');
  }
}
