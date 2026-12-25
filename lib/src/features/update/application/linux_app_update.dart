// Linux self-update backend backed by GitHub Releases.
//
// Downloads a tar.gz bundle + SHA-256 checksum sidecar, verifies integrity via
// `package:crypto`, extracts into a staging directory, checks all required
// bundle entries, preserves `start-embedder.sh` when absent from the archive,
// atomically replaces the bundle (with rollback on swap failure) and optional
// `switch-launcherd`, and restarts the active user systemd service.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/update/application/app_update_port.dart';
import 'package:switch_launcher/src/features/update/models/app_update.dart';
import 'package:switch_launcher/src/shared/io/atomic_file.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/command_runner.dart';
import 'package:switch_launcher/src/shared/system/state_root.dart';

const kDefaultUpdateRepo = 'Thomas-Sohier/launcher';
const kReleaseArchiveName = 'switch-launcher-linux-x86_64.tar.gz';
const kReleaseChecksumName = 'switch-launcher-linux-x86_64.tar.gz.sha256';
const kUpdatePendingMarker = 'update_pending';
const kBootFailuresMarker = 'boot_failures';
const kBootOkMarker = 'boot_ok';

/// Required bundle entries (kept aligned with `deploy/install.sh` and
/// `deploy/deploy_legion.sh`).
const kRequiredBundleEntries = <String>[
  'switch_launcher_embedder',
  'lib/libflutter_engine.so',
  'lib/libapp.so',
  'data/icudtl.dat',
  'data/flutter_assets',
];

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

class LinuxAppUpdate implements AppUpdatePort {
  LinuxAppUpdate({
    required String? installDir,
    String? daemonBinPath,
    String? stateDir,
    String repo = kDefaultUpdateRepo,
    UpdateHttpGet? httpGet,
    UpdateHttpDownload? httpDownload,
    CommandRunner? processRunner,
    String? stagingParentDir,
    DirectoryRenamer? renameDirectory,
  }) : _installDir = installDir,
       _daemonBinPath = daemonBinPath,
       _stateDir = stateDir,
       _repo = repo,
       _httpGet = httpGet ?? _defaultHttpGet,
       _httpDownload = httpDownload ?? _defaultHttpDownload,
       _run = processRunner ?? Process.run,
       _stagingParentDir =
           stagingParentDir ??
           (installDir == null ? null : p.dirname(installDir)),
       _renameDirectory = renameDirectory ?? _defaultRenameDirectory;

  static const _candidateServices = <String>[
    'gamescope-session-plus@ogui-steam.service',
    'switch-launcher.service',
  ];

  static final _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');
  static final _repoPattern = RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$');
  static const _httpTimeout = Duration(seconds: 15);

  final String? _installDir;
  final String? _daemonBinPath;
  final String? _stateDir;
  final String _repo;
  final UpdateHttpGet _httpGet;
  final UpdateHttpDownload _httpDownload;
  final CommandRunner _run;
  final String? _stagingParentDir;
  final DirectoryRenamer _renameDirectory;

  String? _resolveStateDir() {
    final explicit = _stateDir;
    if (explicit != null) {
      return explicit.isEmpty ? null : explicit;
    }
    final env = Platform.environment;
    final hasXdg = (env['XDG_STATE_HOME'] ?? '').isNotEmpty;
    final hasHome = (env['HOME'] ?? '').isNotEmpty;
    if (!hasXdg && !hasHome) return null;
    return launcherStateRoot(env);
  }

  static Future<void> _defaultRenameDirectory(String from, String to) async {
    await Directory(from).rename(to);
  }

  @override
  bool get isSupported {
    final installDir = _installDir;
    if (installDir == null || installDir.isEmpty) return false;
    final binary = File(p.join(installDir, 'switch_launcher_embedder'));
    if (!binary.existsSync()) return false;
    return _isDirectoryWritable(p.dirname(installDir));
  }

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
  Future<AvailableUpdate?> checkLatest(String currentVersion) async {
    if (!_repoPattern.hasMatch(_repo)) {
      throw AppUpdateException('Invalid update repository: $_repo');
    }
    final current = AppVersion.tryParse(currentVersion);
    if (current == null) {
      throw AppUpdateException('Invalid current version: $currentVersion');
    }

    final uri = Uri.https('api.github.com', '/repos/$_repo/releases/latest');
    final body = await _httpGet(
      uri,
      headers: {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'switch-launcher/$currentVersion',
      },
    );

    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException catch (e) {
      throw AppUpdateException('Invalid release response JSON', cause: e);
    }
    if (decoded is! Map<String, Object?>) {
      throw const AppUpdateException('Invalid release response format');
    }

    final tagName = decoded['tag_name'];
    if (tagName is! String || tagName.trim().isEmpty) {
      throw const AppUpdateException('Release response missing tag_name');
    }
    final latest = AppVersion.tryParse(tagName);
    if (latest == null) {
      throw AppUpdateException('Invalid release version tag: $tagName');
    }
    if (latest.compareTo(current) <= 0) {
      return null;
    }

    final notes = decoded['body'] is String ? decoded['body'] as String : '';
    final rawAssets = decoded['assets'];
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

    final archiveAsset = findAsset(kReleaseArchiveName);
    if (archiveAsset == null) {
      throw const AppUpdateException('Release is missing $kReleaseArchiveName');
    }
    final checksumAsset = findAsset(kReleaseChecksumName);
    if (checksumAsset == null) {
      throw const AppUpdateException(
        'Release is missing $kReleaseChecksumName',
      );
    }

    final downloadUrl = _requireHttpsUrl(
      archiveAsset['browser_download_url'],
      kReleaseArchiveName,
    );
    final sha256Url = _requireHttpsUrl(
      checksumAsset['browser_download_url'],
      kReleaseChecksumName,
    );
    final sizeBytes = archiveAsset['size'] is int
        ? archiveAsset['size'] as int
        : null;

    return AvailableUpdate(
      version: latest.toString(),
      tagName: tagName,
      notes: notes,
      downloadUrl: downloadUrl,
      sha256Url: sha256Url,
      sizeBytes: sizeBytes,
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
    if (!isSupported) {
      throw const AppUpdateException(
        'Updates are not available on this installation',
      );
    }

    final installDir = _installDir!;
    final parentDir = _stagingParentDir ?? p.dirname(installDir);
    final downloadUri = Uri.parse(
      _requireHttpsUrl(update.downloadUrl, kReleaseArchiveName),
    );
    final checksumUri = Uri.parse(
      _requireHttpsUrl(update.sha256Url, kReleaseChecksumName),
    );

    final Directory tempDir;
    try {
      tempDir = await Directory(
        parentDir,
      ).createTemp('.switch-launcher-update-');
    } on FileSystemException catch (e) {
      throw AppUpdateException('Could not create staging directory', cause: e);
    }

    try {
      // 1. Download archive + checksum file.
      final archivePath = p.join(tempDir.path, kReleaseArchiveName);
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

      // 2. Verify SHA-256 checksum.
      onProgress?.call(UpdateInstallStage.verifying, null);
      final expectedHash = _parseExpectedSha256(checksumText);
      final actualHash = await _computeFileSha256(archivePath);
      if (actualHash != expectedHash) {
        throw const AppUpdateException('Checksum mismatch');
      }

      // 3. Extract, validate, preserve script, swap atomically.
      onProgress?.call(UpdateInstallStage.installing, null);
      await _extractAndSwap(installDir, archivePath, update.version);
    } on AppUpdateException {
      rethrow;
    } on Object catch (e) {
      throw AppUpdateException('Update installation failed: $e', cause: e);
    } finally {
      await _deleteDirQuietly(tempDir);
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

  Future<void> _extractAndSwap(
    String installDir,
    String archivePath,
    String version,
  ) async {
    final newDir = Directory('$installDir.new');
    final prevDir = Directory('$installDir.prev');

    await _deleteDirQuietly(newDir);
    await newDir.create(recursive: true);

    var swapped = false;
    try {
      await _runChecked([
        'tar',
        '-xzf',
        archivePath,
        '-C',
        newDir.path,
      ], failurePrefix: 'Failed to extract update archive');

      _validateBundleEntries(newDir.path);
      await _preserveStartScript(installDir, newDir.path);
      await _maybeReplaceDaemon(newDir.path);

      await _deleteDirQuietly(prevDir);
      await _renameDirectory(installDir, prevDir.path);
      try {
        await _renameDirectory(newDir.path, installDir);
        swapped = true;
      } on Object catch (e) {
        // Attempt rollback so the previous working install stays intact.
        try {
          await _renameDirectory(prevDir.path, installDir);
        } on Object catch (rollbackError) {
          Log.app.warning(
            'update: failed to roll back previous bundle after swap error: $rollbackError',
          );
        }
        throw AppUpdateException(
          'Failed to activate new update bundle',
          cause: e,
        );
      }

      await _markUpdatePending(version);
    } finally {
      if (!swapped) {
        await _deleteDirQuietly(newDir);
      }
    }
  }

  Future<void> _markUpdatePending(String version) async {
    final stateDir = _resolveStateDir();
    if (stateDir == null) return;
    try {
      await atomicWriteString(
        p.join(stateDir, kUpdatePendingMarker),
        '$version\n',
      );
      await _deleteFileQuietly(File(p.join(stateDir, kBootFailuresMarker)));
    } on Object catch (e) {
      Log.app.warning('update: failed to write update_pending marker: $e');
    }
  }

  @override
  Future<void> confirmBootHealthy() async {
    final stateDir = _resolveStateDir();
    if (stateDir == null) return;
    try {
      await _deleteFileQuietly(File(p.join(stateDir, kUpdatePendingMarker)));
      await _deleteFileQuietly(File(p.join(stateDir, kBootFailuresMarker)));
      await atomicWriteString(
        p.join(stateDir, kBootOkMarker),
        '${DateTime.now().toUtc().toIso8601String()}\n',
      );
    } on Object catch (e) {
      Log.app.warning('update: failed to confirm healthy boot: $e');
    }
  }

  static void _validateBundleEntries(String bundleDir) {
    for (final entry in kRequiredBundleEntries) {
      final fullPath = p.join(bundleDir, entry);
      final type = FileSystemEntity.typeSync(fullPath);
      final isValid = entry == 'data/flutter_assets'
          ? type == FileSystemEntityType.directory
          : type == FileSystemEntityType.file;
      if (!isValid) {
        throw AppUpdateException('Incomplete update bundle: missing $entry');
      }
    }
  }

  Future<void> _preserveStartScript(
    String currentInstallDir,
    String newInstallDir,
  ) async {
    final currentScript = File(p.join(currentInstallDir, 'start-embedder.sh'));
    final newScript = File(p.join(newInstallDir, 'start-embedder.sh'));
    if (!currentScript.existsSync() || newScript.existsSync()) return;

    await currentScript.copy(newScript.path);
    await _runChecked(
      ['chmod', '+x', newScript.path],
      failurePrefix:
          'Failed to preserve executable permission on start-embedder.sh',
    );
  }

  Future<void> _maybeReplaceDaemon(String newInstallDir) async {
    final daemonBinPath = _daemonBinPath;
    if (daemonBinPath == null || daemonBinPath.isEmpty) return;

    final stagedDaemon = File(p.join(newInstallDir, 'bin', 'switch-launcherd'));
    if (!stagedDaemon.existsSync()) return;

    final targetFile = File(daemonBinPath);
    await targetFile.parent.create(recursive: true);
    final tempDaemon = File('$daemonBinPath.new');
    try {
      await stagedDaemon.copy(tempDaemon.path);
      await _runChecked([
        'chmod',
        '+x',
        tempDaemon.path,
      ], failurePrefix: 'Failed to mark switch-launcherd executable');
      await tempDaemon.rename(daemonBinPath);
    } on Object {
      try {
        if (tempDaemon.existsSync()) await tempDaemon.delete();
      } on FileSystemException {
        // Best-effort cleanup.
      }
      rethrow;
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

  static Future<String> _defaultHttpGet(
    Uri uri, {
    Map<String, String> headers = const {},
  }) async {
    final client = HttpClient()..connectionTimeout = _httpTimeout;
    try {
      final request = await client.getUrl(uri).timeout(_httpTimeout);
      request.followRedirects = true;
      request.maxRedirects = 5;
      for (final entry in headers.entries) {
        request.headers.set(entry.key, entry.value);
      }
      final response = await request.close().timeout(_httpTimeout);
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AppUpdateException(
          'HTTP ${response.statusCode} while contacting ${uri.host}',
        );
      }
      return body;
    } on AppUpdateException {
      rethrow;
    } on Object catch (e) {
      throw AppUpdateException('Network request failed: $e', cause: e);
    } finally {
      client.close();
    }
  }

  static Future<void> _defaultHttpDownload(
    Uri uri,
    String destinationPath, {
    Map<String, String> headers = const {},
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) async {
    final client = HttpClient()..connectionTimeout = _httpTimeout;
    IOSink? sink;
    try {
      final request = await client.getUrl(uri).timeout(_httpTimeout);
      request.followRedirects = true;
      request.maxRedirects = 5;
      for (final entry in headers.entries) {
        request.headers.set(entry.key, entry.value);
      }
      final response = await request.close().timeout(_httpTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw AppUpdateException(
          'HTTP ${response.statusCode} while downloading from ${uri.host}',
        );
      }
      final totalBytes = response.contentLength > 0
          ? response.contentLength
          : null;
      var receivedBytes = 0;
      sink = File(destinationPath).openWrite();
      await for (final chunk in response) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        onProgress?.call(receivedBytes, totalBytes);
      }
      await sink.flush();
      await sink.close();
      sink = null;
    } on AppUpdateException {
      rethrow;
    } on Object catch (e) {
      throw AppUpdateException('Download failed: $e', cause: e);
    } finally {
      if (sink != null) {
        await sink.close();
      }
      client.close();
    }
  }
}
