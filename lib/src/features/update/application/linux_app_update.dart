// Linux self-update backend backed by GitHub Releases.
//
// The installation is side by side (`deploy/bundle/`):
//
//   <root>/start-embedder.sh     supervisor, never touched here
//   <root>/versions/<id>/        one complete bundle each
//   <root>/current, previous     relative links into versions/
//
// An update is extracted next to the running version, checked, then `current`
// is switched atomically. `update_pending` is written before the switch: it is
// what lets the supervisor roll back a version that never confirms its boot.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/domain/update_channel.dart';
import 'package:switch_launcher/src/features/update/application/app_update_port.dart';
import 'package:switch_launcher/src/features/update/models/app_update.dart';
import 'package:switch_launcher/src/features/update/models/bundle_layout.dart';
import 'package:switch_launcher/src/features/update/models/release_signing.dart';
import 'package:switch_launcher/src/shared/io/atomic_file.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/command_runner.dart';
import 'package:switch_launcher/src/shared/system/state_root.dart';

export 'package:switch_launcher/src/features/update/models/release_signing.dart'
    show kReleaseArchiveName, kReleaseChecksumName, kReleaseSignatureName;

const kDefaultUpdateRepo = 'Thomas-Sohier/launcher';
const kUpdatePendingMarker = 'update_pending';
const kUpdateRolledBackMarker = 'update_rolled_back';
const kBootFailuresMarker = 'boot_failures';
const kBootOkMarker = 'boot_ok';

/// A download that receives nothing for this long is abandoned.
const kDownloadStallTimeout = Duration(seconds: 30);

/// Upper bounds on what is read from the network.
const kMaxArchiveBytes = 512 * 1024 * 1024;
const kMaxTextBytes = 4 * 1024 * 1024;

/// Release notes are shown in a dialog: longer ones are cut.
const kMaxReleaseNotesLength = 4000;

/// Fetches a UTF-8 response body for [uri].
typedef UpdateHttpGet =
    Future<String> Function(Uri uri, {Map<String, String> headers});

/// Streams [uri] into [destinationPath], reporting received/total byte counts.
typedef UpdateHttpDownload =
    Future<void> Function(
      Uri uri,
      String destinationPath, {
      Map<String, String> headers,
      void Function(int receivedBytes, int? totalBytes)? onProgress,
    });

/// Renames a directory from [from] to [to] (injected in tests for rollback).
typedef DirectoryRenamer = Future<void> Function(String from, String to);

/// Points the link at [linkPath] to [target], atomically.
typedef LinkSwitcher = Future<void> Function(String linkPath, String target);

/// Runs [executable] with [stdin] fed to it (`ssh-keygen -Y verify`).
typedef StdinCommandRunner =
    Future<ProcessResult> Function(
      String executable,
      List<String> arguments,
      List<int> stdin,
    );

/// A response with a status outside 2xx.
class AppUpdateHttpException extends AppUpdateException {
  const AppUpdateHttpException(super.message, this.statusCode);

  final int statusCode;
}

/// Feeds [chunks] to [add], failing on a stall or past [maxBytes].
Future<void> receiveBounded(
  Stream<List<int>> chunks,
  void Function(List<int> chunk) add, {
  required int maxBytes,
  Duration stallTimeout = kDownloadStallTimeout,
  int? totalBytes,
  void Function(int receivedBytes, int? totalBytes)? onProgress,
}) async {
  if (totalBytes != null && totalBytes > maxBytes) {
    throw const AppUpdateException('Download is too large');
  }
  var received = 0;
  try {
    await for (final chunk in chunks.timeout(stallTimeout)) {
      received += chunk.length;
      if (received > maxBytes) {
        throw const AppUpdateException('Download is too large');
      }
      add(chunk);
      onProgress?.call(received, totalBytes);
    }
  } on TimeoutException catch (e) {
    throw AppUpdateException('Download stalled', cause: e);
  }
}

class LinuxAppUpdate implements AppUpdatePort {
  LinuxAppUpdate({
    required String? executablePath,
    String? stateDir,
    String repo = kDefaultUpdateRepo,
    String publicKey = kReleaseSigningPublicKey,
    Map<String, String>? environment,
    UpdateHttpGet? httpGet,
    UpdateHttpDownload? httpDownload,
    CommandRunner? processRunner,
    StdinCommandRunner? stdinRunner,
    DirectoryRenamer? renameDirectory,
    LinkSwitcher? switchLink,
  }) : _executablePath = executablePath,
       _stateDir = stateDir,
       _repo = repo,
       _publicKey = publicKey,
       _environment = environment,
       _httpGet = httpGet ?? _defaultHttpGet,
       _httpDownload = httpDownload ?? _defaultHttpDownload,
       _run = processRunner ?? Process.run,
       _runWithStdin = stdinRunner ?? _defaultStdinRunner,
       _renameDirectory = renameDirectory ?? _defaultRenameDirectory,
       _switchLink = switchLink ?? switchLinkAtomically;

  static const _candidateServices = <String>[
    'gamescope-session-plus@ogui-steam.service',
    'switch-launcher.service',
  ];

  static final _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');
  static final _repoPattern = RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$');
  static final _versionIdPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._+-]*$');
  static const _httpTimeout = Duration(seconds: 15);

  final String? _executablePath;
  final String? _stateDir;
  final String _repo;
  final String _publicKey;
  final Map<String, String>? _environment;
  final UpdateHttpGet _httpGet;
  final UpdateHttpDownload _httpDownload;
  final CommandRunner _run;
  final StdinCommandRunner _runWithStdin;
  final DirectoryRenamer _renameDirectory;
  final LinkSwitcher _switchLink;

  /// Set once this process installed an update: a boot confirmation from it
  /// would clear the marker of a version that has not started yet.
  bool _installed = false;

  Map<String, String> get _env => _environment ?? Platform.environment;

  String? _resolveStateDir() {
    final explicit = _stateDir;
    if (explicit != null) {
      return explicit.isEmpty ? null : explicit;
    }
    final env = _env;
    final hasXdg = (env['XDG_STATE_HOME'] ?? '').isNotEmpty;
    final hasHome = (env['HOME'] ?? '').isNotEmpty;
    if (!hasXdg && !hasHome) return null;
    return launcherStateRoot(env);
  }

  static Future<void> _defaultRenameDirectory(String from, String to) async {
    await Directory(from).rename(to);
  }

  /// Creates the link aside, then renames it over [linkPath] (`rename(2)`
  /// replaces a link itself, never what it points to).
  static Future<void> switchLinkAtomically(
    String linkPath,
    String target,
  ) async {
    final temp = Link('$linkPath.tmp-$pid');
    if (FileSystemEntity.typeSync(temp.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      await temp.delete();
    }
    await temp.create(target);
    await temp.rename(linkPath);
  }

  static Future<ProcessResult> _defaultStdinRunner(
    String executable,
    List<String> arguments,
    List<int> stdin,
  ) async {
    final process = await Process.start(executable, arguments);
    final out = process.stdout.transform(utf8.decoder).join();
    final err = process.stderr.transform(utf8.decoder).join();
    try {
      process.stdin.add(stdin);
      await process.stdin.close();
    } on Object catch (e) {
      // The command ended without reading: its exit code tells why.
      Log.app.fine('update: $executable did not read its input ($e)');
    }
    final exitCode = await process.exitCode;
    return ProcessResult(process.pid, exitCode, await out, await err);
  }

  /// The installation root of [executable] when it runs from
  /// `<root>/versions/<id>/`, null otherwise (flat install, development
  /// build).
  static String? installRootOf(String? executable) {
    if (executable == null || p.basename(executable) != kEmbedderBinary) {
      return null;
    }
    final versions = p.dirname(p.dirname(executable));
    if (p.basename(versions) != 'versions') return null;
    return p.dirname(versions);
  }

  String? get _root => installRootOf(_executablePath);

  @override
  bool get isSupported {
    final root = _root;
    if (root == null) return false;
    return Link(p.join(root, 'current')).existsSync() &&
        _isDirectoryWritable(root) &&
        _isDirectoryWritable(p.join(root, 'versions'));
  }

  @override
  String get unsupportedMessage => _root == null
      ? 'Run install.sh from a release once to enable updates'
      : 'Updates are not available on this installation';

  static bool _isDirectoryWritable(String dirPath) {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return false;
    final stat = FileStat.statSync(dirPath);
    // Fast path: no write bit set for owner, group, or others.
    if (stat.type != FileSystemEntityType.directory ||
        (stat.mode & 0x92) == 0) {
      return false;
    }
    // Verify actual write access (covers read-only mounts and foreign ownership)
    // without leaving any temp file behind.
    final probe = File(
      p.join(
        dirPath,
        '.switch-launcher-write-probe-$pid-${DateTime.now().microsecondsSinceEpoch}',
      ),
    );
    try {
      probe.createSync(exclusive: true);
      return true;
    } on FileSystemException {
      return false;
    } finally {
      try {
        if (probe.existsSync()) probe.deleteSync();
      } on FileSystemException {
        // Best-effort cleanup.
      }
    }
  }

  @override
  Future<AvailableUpdate?> checkLatest(
    String currentVersion, {
    UpdateChannel channel = UpdateChannel.stable,
  }) async {
    if (!_repoPattern.hasMatch(_repo)) {
      throw AppUpdateException('Invalid update repository: $_repo');
    }
    final current = AppVersion.tryParse(currentVersion);
    if (current == null) {
      throw AppUpdateException('Invalid current version: $currentVersion');
    }

    final beta = channel == UpdateChannel.beta;
    final uri = Uri.https(
      'api.github.com',
      '/repos/$_repo/releases${beta ? '' : '/latest'}',
      beta ? const {'per_page': '30'} : null,
    );
    final String body;
    try {
      body = await _httpGet(
        uri,
        headers: {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'switch-launcher/$currentVersion',
        },
      );
    } on AppUpdateHttpException catch (e) {
      // Nothing published yet.
      if (e.statusCode == HttpStatus.notFound) return null;
      rethrow;
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException catch (e) {
      throw AppUpdateException('Invalid release response JSON', cause: e);
    }

    final Map<String, Object?> release;
    final AppVersion latest;
    if (beta) {
      if (decoded is! List<Object?>) {
        throw const AppUpdateException('Invalid release response format');
      }
      final published = <({AppVersion version, Map<String, Object?> release})>[
        for (final item in decoded)
          if (item is Map<String, Object?> && item['draft'] != true)
            if (item['tag_name'] case final String tag)
              if (AppVersion.tryParse(tag) case final version?)
                (version: version, release: item),
      ]..sort((a, b) => b.version.compareTo(a.version));
      if (published.isEmpty) return null;
      latest = published.first.version;
      release = published.first.release;
    } else {
      if (decoded is! Map<String, Object?>) {
        throw const AppUpdateException('Invalid release response format');
      }
      final tag = decoded['tag_name'];
      if (tag is! String || tag.trim().isEmpty) {
        throw const AppUpdateException('Release response missing tag_name');
      }
      final version = AppVersion.tryParse(tag);
      if (version == null) {
        throw AppUpdateException('Invalid release version tag: $tag');
      }
      release = decoded;
      latest = version;
    }
    if (latest.compareTo(current) <= 0) return null;

    final rawNotes = release['body'];
    var notes = rawNotes is String ? rawNotes : '';
    if (notes.length > kMaxReleaseNotesLength) {
      notes = '${notes.substring(0, kMaxReleaseNotesLength)}…';
    }
    final rawAssets = release['assets'];
    if (rawAssets is! List<Object?>) {
      throw const AppUpdateException('Release response missing assets');
    }

    Map<String, Object?>? findAsset(String name) {
      for (final item in rawAssets) {
        if (item is Map<String, Object?> && item['name'] == name) {
          return item;
        }
      }
      return null;
    }

    Map<String, Object?> requireAsset(String name) =>
        findAsset(name) ??
        (throw AppUpdateException('Release is missing $name'));

    final archive = requireAsset(kReleaseArchiveName);
    final checksum = requireAsset(kReleaseChecksumName);
    final signature = findAsset(kReleaseSignatureName);
    final size = archive['size'];
    final tagName = release['tag_name'];

    return AvailableUpdate(
      version: latest.toString(),
      tagName: tagName is String ? tagName : 'v$latest',
      notes: notes,
      downloadUrl: _requireHttpsUrl(
        archive['browser_download_url'],
        kReleaseArchiveName,
      ),
      sha256Url: _requireHttpsUrl(
        checksum['browser_download_url'],
        kReleaseChecksumName,
      ),
      signatureUrl: signature == null
          ? null
          : _requireHttpsUrl(
              signature['browser_download_url'],
              kReleaseSignatureName,
            ),
      sizeBytes: size is int ? size : null,
    );
  }

  static String _requireHttpsUrl(Object? raw, String assetName) {
    if (raw is! String || raw.trim().isEmpty) {
      throw AppUpdateException('Missing download URL for $assetName');
    }
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw AppUpdateException('Invalid download URL for $assetName');
    }
    return raw;
  }

  @override
  Future<void> install(
    AvailableUpdate update, {
    void Function(UpdateInstallStage stage, double? progress)? onProgress,
  }) async {
    if (!isSupported) throw AppUpdateException(unsupportedMessage);
    final root = _root!;
    if (!_versionIdPattern.hasMatch(update.version)) {
      throw AppUpdateException('Invalid release version: ${update.version}');
    }
    final downloadUri = Uri.parse(
      _requireHttpsUrl(update.downloadUrl, kReleaseArchiveName),
    );
    final checksumUri = Uri.parse(
      _requireHttpsUrl(update.sha256Url, kReleaseChecksumName),
    );

    Directory? downloadDir;
    Directory? staging;
    try {
      final workDir = downloadDir = await Directory(
        root,
      ).createTemp('.switch-launcher-update-');
      // 1. Download archive + checksum file.
      final archivePath = p.join(workDir.path, kReleaseArchiveName);
      onProgress?.call(UpdateInstallStage.downloading, 0);
      final headers = <String, String>{
        'User-Agent': 'switch-launcher/${update.version}',
      };
      await _httpDownload(
        downloadUri,
        archivePath,
        headers: headers,
        onProgress: (received, total) {
          final double? fraction = (total != null && total > 0)
              ? (received / total).clamp(0.0, 1.0)
              : null;
          onProgress?.call(UpdateInstallStage.downloading, fraction);
        },
      );
      final checksumText = await _httpGet(checksumUri, headers: headers);

      // 2. Verify the signature of the checksum, then the checksum.
      onProgress?.call(UpdateInstallStage.verifying, null);
      await _verifySignature(update, checksumText, workDir.path, headers);
      final expectedHash = _parseExpectedSha256(checksumText);
      final actualHash = await _computeFileSha256(archivePath);
      if (actualHash != expectedHash) {
        throw const AppUpdateException('Checksum mismatch');
      }

      // 3. Extract beside the other versions, check, switch.
      onProgress?.call(UpdateInstallStage.installing, null);
      final extracted = staging = await Directory(
        p.join(root, 'versions'),
      ).createTemp('.staging-');
      await _runChecked([
        'tar',
        '-xzf',
        archivePath,
        '-C',
        extracted.path,
      ], failurePrefix: 'Failed to extract update archive');
      _validateBundle(extracted.path, update.version);
      await _activate(root, extracted, update.version);
    } on AppUpdateException {
      rethrow;
    } on Object catch (e) {
      throw AppUpdateException('Update installation failed: $e', cause: e);
    } finally {
      if (downloadDir != null) await _deleteDirQuietly(downloadDir);
      // Gone already when the update was activated.
      if (staging != null) await _deleteDirQuietly(staging);
    }
  }

  Future<void> _verifySignature(
    AvailableUpdate update,
    String checksumText,
    String workDir,
    Map<String, String> headers,
  ) async {
    if (_publicKey.isEmpty) {
      Log.app.warning(
        'update: no signing key in this build, the release is not '
        'authenticated',
      );
      return;
    }
    final url = update.signatureUrl;
    if (url == null) {
      throw const AppUpdateException('The release is not signed');
    }
    final signature = await _httpGet(
      Uri.parse(_requireHttpsUrl(url, kReleaseSignatureName)),
      headers: headers,
    );
    final signatureFile = File(p.join(workDir, kReleaseSignatureName));
    final signersFile = File(p.join(workDir, 'allowed_signers'));
    await signatureFile.writeAsString(signature);
    await signersFile.writeAsString(
      allowedSignersLine(_publicKey, update.version),
    );
    final ProcessResult result;
    try {
      result = await _runWithStdin('ssh-keygen', [
        '-Y',
        'verify',
        '-f',
        signersFile.path,
        '-I',
        kReleaseSigningIdentity,
        '-n',
        releaseSignatureNamespace(update.version),
        '-s',
        signatureFile.path,
      ], utf8.encode(checksumText));
    } on ProcessException catch (e) {
      throw AppUpdateException(
        'ssh-keygen is needed to verify the release signature',
        cause: e,
      );
    }
    if (result.exitCode != 0) {
      throw AppUpdateException(
        'Invalid release signature',
        cause: '${result.stderr}'.trim(),
      );
    }
  }

  static String _parseExpectedSha256(String checksumText) {
    final trimmed = checksumText.trim();
    if (trimmed.isEmpty) {
      throw const AppUpdateException('Checksum file is empty');
    }
    final firstToken = trimmed.split(RegExp(r'\s+')).first.toLowerCase();
    if (!_sha256Pattern.hasMatch(firstToken)) {
      throw const AppUpdateException('Invalid SHA-256 checksum format');
    }
    return firstToken;
  }

  static Future<String> _computeFileSha256(String filePath) async {
    final digest = await sha256.bind(File(filePath).openRead()).first;
    return digest.toString().toLowerCase();
  }

  static void _validateBundle(String bundleDir, String version) {
    for (final entry in kRequiredBundleEntries) {
      final type = FileSystemEntity.typeSync(p.join(bundleDir, entry.path));
      final expected = entry.isDirectory
          ? FileSystemEntityType.directory
          : FileSystemEntityType.file;
      if (type != expected) {
        throw AppUpdateException(
          'Incomplete update bundle: missing ${entry.path}',
        );
      }
    }
    final declared = File(
      p.join(bundleDir, 'VERSION'),
    ).readAsStringSync().trim();
    final parsed = AppVersion.tryParse(declared);
    if (parsed == null || parsed != AppVersion.tryParse(version)) {
      throw AppUpdateException(
        'The archive holds version $declared, not $version',
      );
    }
  }

  /// The version directory the link at [linkPath] names, or null.
  static String? _linkedId(String linkPath) {
    final link = Link(linkPath);
    if (!link.existsSync()) return null;
    return p.basename(link.targetSync());
  }

  static String _versionTarget(String id) => p.join('versions', id);

  /// The running version is never deleted nor written over.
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
    for (final unit in _candidateServices) {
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

  Future<ProcessResult> _exec(List<String> argv) async {
    try {
      return await _run(argv.first, argv.sublist(1));
    } on ProcessException catch (e) {
      throw AppUpdateException(
        'Failed to run ${argv.first}: ${e.message}',
        cause: e,
      );
    }
  }

  Future<void> _runChecked(
    List<String> argv, {
    required String failurePrefix,
  }) async {
    final result = await _exec(argv);
    if (result.exitCode != 0) {
      final detail = '${result.stderr}'.trim();
      throw AppUpdateException(
        detail.isEmpty
            ? '$failurePrefix (exit code ${result.exitCode})'
            : '$failurePrefix: $detail',
      );
    }
  }

  static Future<void> _deleteDirQuietly(Directory dir) async {
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } on FileSystemException catch (e) {
      Log.app.warning('update: failed to delete directory ${dir.path}: $e');
    }
  }

  static Future<void> _deleteFileQuietly(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } on FileSystemException catch (e) {
      Log.app.warning('update: failed to delete file ${file.path}: $e');
    }
  }

  static Future<HttpClientResponse> _open(
    HttpClient client,
    Uri uri,
    Map<String, String> headers,
  ) async {
    final request = await client.getUrl(uri).timeout(_httpTimeout);
    request.followRedirects = true;
    request.maxRedirects = 5;
    for (final entry in headers.entries) {
      request.headers.set(entry.key, entry.value);
    }
    final response = await request.close().timeout(_httpTimeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AppUpdateHttpException(
        'HTTP ${response.statusCode} while contacting ${uri.host}',
        response.statusCode,
      );
    }
    return response;
  }

  static Future<String> _defaultHttpGet(
    Uri uri, {
    Map<String, String> headers = const {},
  }) async {
    final client = HttpClient()..connectionTimeout = _httpTimeout;
    try {
      final response = await _open(client, uri, headers);
      final bytes = BytesBuilder(copy: false);
      await receiveBounded(response, bytes.add, maxBytes: kMaxTextBytes);
      return utf8.decode(bytes.takeBytes());
    } on AppUpdateException {
      rethrow;
    } on Object catch (e) {
      throw AppUpdateException('Network request failed: $e', cause: e);
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> _defaultHttpDownload(
    Uri uri,
    String destinationPath, {
    Map<String, String> headers = const {},
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) async {
    final client = HttpClient()..connectionTimeout = _httpTimeout;
    try {
      final response = await _open(client, uri, headers);
      final sink = File(destinationPath).openWrite();
      try {
        await receiveBounded(
          response,
          sink.add,
          maxBytes: kMaxArchiveBytes,
          totalBytes: response.contentLength > 0
              ? response.contentLength
              : null,
          onProgress: onProgress,
        );
        await sink.flush();
      } finally {
        await sink.close();
      }
    } on AppUpdateException {
      rethrow;
    } on Object catch (e) {
      throw AppUpdateException('Download failed: $e', cause: e);
    } finally {
      client.close(force: true);
    }
  }
}
