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

part 'linux_app_update_fetch.dart';
part 'linux_app_update_install.dart';
part 'linux_app_update_verify.dart';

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

abstract class _LinuxAppUpdateBase implements AppUpdatePort {
  _LinuxAppUpdateBase({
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

  static final _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');
  static final _repoPattern = RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$');
  static final _versionIdPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._+-]*$');
  static const _httpTimeout = Duration(seconds: 15);
  static const _candidateServices = <String>[
    'gamescope-session-plus@ogui-steam.service',
    'switch-launcher.service',
  ];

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

  Future<void> _activate(String root, Directory staging, String version);
}

class LinuxAppUpdate extends _LinuxAppUpdateBase
    with _LinuxAppUpdateFetch, _LinuxAppUpdateVerify, _LinuxAppUpdateInstall {
  LinuxAppUpdate({
    required super.executablePath,
    super.stateDir,
    super.repo,
    super.publicKey,
    super.environment,
    super.httpGet,
    super.httpDownload,
    super.processRunner,
    super.stdinRunner,
    super.renameDirectory,
    super.switchLink,
  });

  static String? installRootOf(String? executable) =>
      _LinuxAppUpdateBase.installRootOf(executable);

  static Future<void> switchLinkAtomically(String linkPath, String target) =>
      _LinuxAppUpdateBase.switchLinkAtomically(linkPath, target);
}

Future<void> _deleteDirQuietly(Directory dir) async {
  try {
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  } on FileSystemException catch (e) {
    Log.app.warning('update: failed to delete directory ${dir.path}: $e');
  }
}

Future<void> _deleteFileQuietly(File file) async {
  try {
    if (await file.exists()) {
      await file.delete();
    }
  } on FileSystemException catch (e) {
    Log.app.warning('update: failed to delete file ${file.path}: $e');
  }
}
