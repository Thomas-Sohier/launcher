// The release pipeline: bumps the version from the commits, checks, builds,
// tags, pushes and publishes the GitHub release, all from this machine.
//
// Usage: dart run tool/release.dart [auto|patch|minor|major|beta] [options]

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/update/models/bundle_layout.dart';
import 'package:switch_launcher/src/features/update/models/release_signing.dart';

import 'release/plan.dart';

const _defaultRepo = 'Thomas-Sohier/launcher';
const _signingKeyVariable = 'SWITCH_LAUNCHER_SIGNING_KEY';

const _usage =
    '''
Usage: dart run tool/release.dart [auto|patch|minor|major|beta] [options]

  auto (default)        feat: minor; fix, perf, refactor: patch; else nothing
  patch, minor          force that level
  beta                  X.Y.Z-beta.N, published as a prerelease
  major                 needs --confirm-major=X.0.0: the user's decision only

  --dry-run             check, build, package and smoke-test, then restore the
                        tree: no commit, tag, push or release
  --resume vX.Y.Z       finish a release whose commit and tag already exist
  --confirm-major=X.0.0
  --signing-key <path>  private key (else \$$_signingKeyVariable)
  --repo <owner/name>   (default: $_defaultRepo)
  -h, --help''';

/// The files the pipeline writes, then commits.
const _pubspecPath = 'pubspec.yaml';
const _appVersionPath = 'lib/src/app/app_version.dart';
const _changelogPath = 'CHANGELOG.md';
const _releaseFiles = [_pubspecPath, _appVersionPath, _changelogPath];

/// Runs [argv]. With [inherit], the command talks to the terminal and nothing
/// is captured.
typedef ReleaseRunner =
    Future<ProcessResult> Function(
      List<String> argv, {
      String? workingDirectory,
      Map<String, String>? environment,
      List<int>? stdin,
      bool inherit,
    });

Future<ProcessResult> runProcess(
  List<String> argv, {
  String? workingDirectory,
  Map<String, String>? environment,
  List<int>? stdin,
  bool inherit = false,
}) async {
  final process = await Process.start(
    argv.first,
    argv.sublist(1),
    workingDirectory: workingDirectory,
    environment: environment,
    includeParentEnvironment: environment == null,
    mode: inherit ? ProcessStartMode.inheritStdio : ProcessStartMode.normal,
  );
  if (inherit) {
    return ProcessResult(process.pid, await process.exitCode, '', '');
  }
  final out = process.stdout.transform(utf8.decoder).join();
  final err = process.stderr.transform(utf8.decoder).join();
  if (stdin != null) process.stdin.add(stdin);
  await process.stdin.close();
  final code = await process.exitCode;
  return ProcessResult(process.pid, code, await out, await err);
}

class ReleaseOptions {
  const ReleaseOptions({
    this.level = ReleaseLevel.auto,
    this.dryRun = false,
    this.resume,
    this.confirmMajor,
    this.signingKey,
    this.repo = _defaultRepo,
    this.showHelp = false,
  });

  final ReleaseLevel level;
  final bool dryRun;
  final String? resume;
  final String? confirmMajor;
  final String? signingKey;
  final String repo;
  final bool showHelp;
}

ReleaseOptions parseReleaseArgs(List<String> args) {
  ReleaseLevel? level;
  var dryRun = false;
  String? resume;
  String? confirmMajor;
  String? signingKey;
  var repo = _defaultRepo;
  var showHelp = false;
  var i = 0;
  String value(String flag) {
    final arg = args[i];
    if (arg.startsWith('$flag=')) return arg.substring(flag.length + 1);
    if (i + 1 >= args.length) throw FormatException('$flag needs a value');
    return args[++i];
  }

  for (; i < args.length; i++) {
    final arg = args[i];
    final flag = arg.split('=').first;
    switch (flag) {
      case '--dry-run':
        dryRun = true;
      case '--resume':
        resume = value(flag);
      case '--confirm-major':
        confirmMajor = value(flag);
      case '--signing-key':
        signingKey = value(flag);
      case '--repo':
        repo = value(flag);
      case '-h' || '--help':
        showHelp = true;
      default:
        final parsed = ReleaseLevel.values.asNameMap()[arg];
        if (parsed == null || level != null) {
          throw FormatException('Unknown argument: $arg');
        }
        level = parsed;
    }
  }
  if (!RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$').hasMatch(repo)) {
    throw FormatException('Invalid --repo value: $repo');
  }
  if (resume != null && (dryRun || level != null || confirmMajor != null)) {
    throw const FormatException('--resume takes no level nor --dry-run');
  }
  return ReleaseOptions(
    level: level ?? ReleaseLevel.auto,
    dryRun: dryRun,
    resume: resume,
    confirmMajor: confirmMajor,
    signingKey: signingKey,
    repo: repo,
    showHelp: showHelp,
  );
}

Future<void> main(List<String> arguments) async {
  final ReleaseOptions options;
  try {
    options = parseReleaseArgs(arguments);
  } on FormatException catch (e) {
    stderr
      ..writeln(e.message)
      ..writeln(_usage);
    exitCode = 64;
    return;
  }
  if (options.showHelp) {
    stdout.writeln(_usage);
    return;
  }
  exitCode = await Releaser(
    root: Directory.current.path,
    options: options,
  ).run();
}

class Releaser {
  Releaser({
    required this.root,
    required this.options,
    ReleaseRunner runner = runProcess,
    this.publicKey = kReleaseSigningPublicKey,
    Map<String, String>? environment,
    DateTime Function()? now,
    void Function(String line)? log,
  }) : _run = runner,
       environment = environment ?? Platform.environment,
       now = now ?? DateTime.now,
       log = log ?? stdout.writeln;

  final String root;
  final ReleaseOptions options;
  final ReleaseRunner _run;
  final String publicKey;
  final Map<String, String> environment;
  final DateTime Function() now;
  final void Function(String line) log;

  String? get _signingKey =>
      options.signingKey ?? environment[_signingKeyVariable];

  /// Exit code: 0 done (or nothing to do), 1 failed or refused.
  Future<int> run() async {
    try {
      final resume = options.resume;
      if (resume != null) {
        await _resume(resume);
      } else {
        await _release();
      }
      return 0;
    } on ReleaseRefused catch (e) {
      log('Release stopped: ${e.message}');
      return 1;
    }
  }

  // --- Commands -------------------------------------------------------------

  Future<ProcessResult> _try(List<String> argv) =>
      _run(argv, workingDirectory: root);

  /// Standard output of [argv]; a failure stops the release.
  Future<String> _ok(List<String> argv) async {
    final result = await _try(argv);
    if (result.exitCode != 0) {
      throw ReleaseRefused(
        '`${argv.join(' ')}` failed (${result.exitCode}): '
        '${'${result.stderr}'.trim()}',
      );
    }
    return '${result.stdout}'.trim();
  }

  Future<void> _stream(List<String> argv, String what) async {
    final result = await _run(argv, workingDirectory: root, inherit: true);
    if (result.exitCode != 0) {
      throw ReleaseRefused('$what failed (exit ${result.exitCode}).');
    }
  }

  // --- Preflight ------------------------------------------------------------

  Future<void> _fetchAndAuthenticate() async {
    await _ok(['git', 'fetch', '--tags', 'origin']);
    if ((await _try(['gh', 'auth', 'status'])).exitCode != 0) {
      throw const ReleaseRefused(
        'gh is not authenticated: run `gh auth login`.',
      );
    }
  }

  Future<void> _preflight() async {
    final branch = await _ok(['git', 'rev-parse', '--abbrev-ref', 'HEAD']);
    if (branch != 'main') {
      throw ReleaseRefused('Releases are made from main, not $branch.');
    }
    if ((await _ok(['git', 'status', '--porcelain'])).isNotEmpty) {
      throw const ReleaseRefused(
        'The tree is not clean: commit the work first.',
      );
    }
    await _fetchAndAuthenticate();
    if (await _ok(['git', 'rev-list', '--count', 'HEAD..origin/main']) != '0') {
      throw const ReleaseRefused(
        'main is behind origin/main or has diverged from it.',
      );
    }
    final unpushed = await _ok([
      'git',
      'log',
      '--oneline',
      'origin/main..HEAD',
    ]);
    if (unpushed.isNotEmpty) {
      log('Unpushed commits, which the release will push:\n$unpushed');
    }
  }

  Future<bool> _remoteHasTag(String tag) async => (await _ok([
    'git',
    'ls-remote',
    '--tags',
    'origin',
    'refs/tags/$tag',
  ])).isNotEmpty;

  Future<bool> _releaseExists(String tag) async {
    final result = await _try([
      'gh',
      'release',
      'view',
      tag,
      '--repo',
      options.repo,
      '--json',
      'tagName',
    ]);
    if (result.exitCode == 0) return true;
    final error = '${result.stderr}';
    if (error.contains('release not found')) return false;
    throw ReleaseRefused('Could not look up release $tag: ${error.trim()}');
  }

  // --- Version --------------------------------------------------------------

  String _read(String path) => File(p.join(root, path)).readAsStringSync();

  Version _treeVersion() {
    final pubspec = RegExp(
      r'^version:\s*([^\s+]+)',
      multiLine: true,
    ).firstMatch(_read(_pubspecPath))?.group(1);
    final app = RegExp(
      r"const\s+kAppVersion\s*=\s*'([^']+)'",
    ).firstMatch(_read(_appVersionPath))?.group(1);
    final version = pubspec == null ? null : Version.tryParse(pubspec);
    if (version == null || pubspec != app) {
      throw ReleaseRefused(
        'pubspec.yaml ($pubspec) and kAppVersion ($app) must hold the same '
        'X.Y.Z[-beta.N] version.',
      );
    }
    return version;
  }

  Future<List<Commit>> _commitsSince(Version? tag) async {
    final range = tag == null ? 'HEAD' : 'v$tag..HEAD';
    final output = await _ok(['git', 'log', '--format=%s%x1f%b%x1e', range]);
    return [
      for (final record in output.split('\x1e'))
        if (record.trim().isNotEmpty)
          Commit(
            record.split('\x1f').first.trim(),
            record.split('\x1f').skip(1).join('\x1f'),
          ),
    ];
  }

  Future<List<Version>> _tags() async => [
    for (final line in (await _ok([
      'git',
      'tag',
      '--merged',
      'HEAD',
      '--list',
      'v*',
    ])).split('\n'))
      if (Version.tryParse(line) case final version?) version,
  ];

  // --- Release --------------------------------------------------------------

  Future<void> _release() async {
    await _preflight();
    final current = _treeVersion();
    final tags = await _tags()
      ..sort();
    final last = tags.lastOrNull;
    if (last != null) {
      // A release left half done comes first.
      if (!await _remoteHasTag('v$last') || !await _releaseExists('v$last')) {
        throw ReleaseRefused(
          'v$last is tagged but not published: '
          'dart run tool/release.dart --resume v$last',
        );
      }
    }
    final stable = tags.where((v) => v.beta == null).lastOrNull;
    final sinceStable = await _commitsSince(stable);
    final decision = decide(
      level: options.level,
      tags: tags,
      pubspec: current,
      sinceStable: sinceStable,
      sinceLast: await _commitsSince(last),
      confirmMajor: options.confirmMajor,
    );
    if (decision is! Release) {
      log(decision.reason);
      return;
    }
    final version = decision.version;
    final tag = 'v$version';
    final notes = releaseNotes(sinceStable);
    log('Version $version (${decision.reason})\n\n$notes\n');

    if ((await _try([
          'git',
          'rev-parse',
          '-q',
          '--verify',
          'refs/tags/$tag',
        ])).exitCode ==
        0) {
      throw ReleaseRefused('The tag $tag already exists.');
    }
    if (await _remoteHasTag(tag)) {
      throw ReleaseRefused('The tag $tag already exists on origin.');
    }
    if (await _releaseExists(tag)) {
      throw ReleaseRefused('The release $tag already exists.');
    }
    _requireSigningKey();

    final originals = {
      for (final path in _releaseFiles)
        path: File(p.join(root, path)).existsSync() ? _read(path) : null,
    };
    final outDir = p.join(
      root,
      'build',
      'release',
      options.dryRun ? 'dry-run' : tag,
    );
    var committed = false;
    try {
      _writeVersion(version, notes, originals[_changelogPath] ?? '');
      log('==> Checking');
      await _stream([
        'dart',
        'run',
        'tool/check.dart',
        '--require-native',
      ], 'The check');
      log('==> Building');
      await _stream([
        'dart',
        'run',
        'tool/build_embedder.dart',
        '--mode=release',
      ], 'The build');
      await _package(version, outDir);
      await _smokeTest(version, outDir);
      if (options.dryRun) {
        log(
          '\nDry run of $tag passed (archive in $outDir). Nothing was '
          'committed, tagged, pushed or published.',
        );
        return;
      }
      await _ok(['git', 'add', '--', ..._releaseFiles]);
      await _ok(['git', 'commit', '-m', 'chore(release): $tag']);
      committed = true;
    } finally {
      if (!committed) await _restore(originals);
    }

    final tagged = await _try(['git', 'tag', '-a', tag, '-m', tag]);
    if (tagged.exitCode != 0) {
      throw ReleaseRefused(
        'The release commit exists locally but the tag failed: '
        '${'${tagged.stderr}'.trim()}\nCreate it (git tag -a $tag -m $tag), '
        'then: dart run tool/release.dart --resume $tag',
      );
    }
    await _push('HEAD', tag);
    await _publish(version, outDir, notes);
  }

  void _requireSigningKey() {
    if (publicKey.isEmpty) return;
    final key = _signingKey;
    if (key == null || key.isEmpty || !File(key).existsSync()) {
      // The path itself stays out of the output.
      throw const ReleaseRefused(
        'This build expects signed releases: give the private key with '
        '--signing-key or \$$_signingKeyVariable (an existing file).',
      );
    }
  }

  void _writeVersion(Version version, String notes, String changelog) {
    File(p.join(root, _pubspecPath)).writeAsStringSync(
      _read(_pubspecPath).replaceFirst(
        RegExp(r'^version:.*$', multiLine: true),
        'version: $version',
      ),
    );
    File(p.join(root, _appVersionPath)).writeAsStringSync(
      _read(_appVersionPath).replaceFirst(
        RegExp(r"const\s+kAppVersion\s*=\s*'[^']*'"),
        "const kAppVersion = '$version'",
      ),
    );
    final date = now().toIso8601String().substring(0, 10);
    File(p.join(root, _changelogPath)).writeAsStringSync(
      addToChangelog(changelog, version: version, date: date, notes: notes),
    );
  }

  /// Puts back the files the pipeline wrote, and only those.
  Future<void> _restore(Map<String, String?> originals) async {
    await _try(['git', 'reset', '-q', '--', ..._releaseFiles]);
    for (final MapEntry(key: path, value: content) in originals.entries) {
      final file = File(p.join(root, path));
      if (content != null) {
        file.writeAsStringSync(content);
      } else if (file.existsSync()) {
        file.deleteSync();
      }
    }
  }

  // --- Package and smoke test -----------------------------------------------

  Future<String> _sha256(File file) async =>
      (await sha256.bind(file.openRead()).first).toString();

  Future<void> _package(Version version, String outDir) async {
    log('==> Packaging');
    final bundle = p.join(root, 'build', 'embedder', 'release', 'bundle');
    _requireEntries(bundle);
    final out = Directory(outDir);
    if (out.existsSync()) out.deleteSync(recursive: true);
    out.createSync(recursive: true);
    final archive = p.join(outDir, kReleaseArchiveName);
    await _ok(['tar', '-czf', archive, '-C', bundle, '.']);
    final checksum = File(p.join(outDir, kReleaseChecksumName));
    checksum.writeAsStringSync(
      '${await _sha256(File(archive))}  $kReleaseArchiveName\n',
    );
    if (publicKey.isEmpty) {
      log('No signing key in release_signing.dart: the release is unsigned.');
      return;
    }
    // ssh-keygen may ask for the passphrase: it keeps the terminal.
    await _stream([
      'ssh-keygen',
      '-Y',
      'sign',
      '-f',
      _signingKey!,
      '-n',
      releaseSignatureNamespace('$version'),
      checksum.path,
    ], 'Signing');
  }

  void _requireEntries(String bundle) {
    for (final entry in kRequiredBundleEntries) {
      final type = FileSystemEntity.typeSync(p.join(bundle, entry.path));
      final expected = entry.isDirectory
          ? FileSystemEntityType.directory
          : FileSystemEntityType.file;
      if (type != expected) {
        throw ReleaseRefused('Incomplete bundle: missing ${entry.path}.');
      }
    }
  }

  /// Checksum, then signature, of the archive in [outDir].
  Future<void> _verifyArchive(Version version, String outDir) async {
    final archive = File(p.join(outDir, kReleaseArchiveName));
    final checksum = File(p.join(outDir, kReleaseChecksumName));
    if (!archive.existsSync() || !checksum.existsSync()) {
      throw ReleaseRefused('No built archive in $outDir.');
    }
    if (checksum.readAsStringSync().split(' ').first !=
        await _sha256(archive)) {
      throw ReleaseRefused('The archive in $outDir does not match its hash.');
    }
    if (publicKey.isEmpty) return;
    final signature = File(p.join(outDir, kReleaseSignatureName));
    if (!signature.existsSync()) {
      throw ReleaseRefused('No signature in $outDir.');
    }
    final temp = Directory.systemTemp.createTempSync('release_signers_');
    try {
      final signers = File(p.join(temp.path, 'allowed_signers'))
        ..writeAsStringSync(allowedSignersLine(publicKey, '$version'));
      final result = await _run([
        'ssh-keygen',
        '-Y',
        'verify',
        '-f',
        signers.path,
        '-I',
        kReleaseSigningIdentity,
        '-n',
        releaseSignatureNamespace('$version'),
        '-s',
        signature.path,
      ], stdin: checksum.readAsBytesSync());
      if (result.exitCode != 0) {
        throw const ReleaseRefused(
          'The signature does not match the public key of '
          'release_signing.dart.',
        );
      }
    } finally {
      temp.deleteSync(recursive: true);
    }
  }

  /// What a console does with the archive: extract, check, install.
  Future<void> _smokeTest(Version version, String outDir) async {
    log('==> Smoke-testing the archive');
    await _verifyArchive(version, outDir);
    final temp = Directory.systemTemp.createTempSync('release_smoke_');
    try {
      final bundle = Directory(p.join(temp.path, 'bundle'))..createSync();
      final home = Directory(p.join(temp.path, 'home'))..createSync();
      await _ok([
        'tar',
        '-xzf',
        p.join(outDir, kReleaseArchiveName),
        '-C',
        bundle.path,
      ]);
      _requireEntries(bundle.path);
      final declared = File(
        p.join(bundle.path, 'VERSION'),
      ).readAsStringSync().trim();
      if (declared != '$version') {
        throw ReleaseRefused('The archive holds version $declared.');
      }
      final result = await _run(
        ['bash', p.join(bundle.path, 'install.sh'), '--session', 'none'],
        environment: {
          'HOME': home.path,
          'PATH': environment['PATH'] ?? '/usr/bin:/bin',
        },
      );
      final installed = File(
        p.join(
          home.path,
          '.local',
          'lib',
          'switch-launcher-embedder',
          'current',
          kEmbedderBinary,
        ),
      );
      if (result.exitCode != 0 || !installed.existsSync()) {
        throw ReleaseRefused(
          'install.sh of the archive failed: ${result.stderr}',
        );
      }
    } finally {
      temp.deleteSync(recursive: true);
    }
  }

  // --- Push and publish -----------------------------------------------------

  Future<void> _push(String commit, String tag) async {
    log('==> Pushing main and $tag');
    final result = await _try([
      'git',
      'push',
      '--atomic',
      'origin',
      '$commit:refs/heads/main',
      'refs/tags/$tag',
    ]);
    if (result.exitCode != 0) {
      throw ReleaseRefused(
        'The push failed: ${'${result.stderr}'.trim()}\n'
        'The release commit and the tag $tag exist locally, nothing is on '
        'origin. Once the cause is fixed: '
        'dart run tool/release.dart --resume $tag',
      );
    }
  }

  List<String> _assets(String outDir) => [
    p.join(outDir, kReleaseArchiveName),
    p.join(outDir, kReleaseChecksumName),
    if (publicKey.isNotEmpty) p.join(outDir, kReleaseSignatureName),
  ];

  /// The assets of the release that are there with the right size.
  Future<Set<String>> _publishedAssets(String tag, String outDir) async {
    final json = await _ok([
      'gh',
      'release',
      'view',
      tag,
      '--repo',
      options.repo,
      '--json',
      'assets',
    ]);
    final decoded = jsonDecode(json);
    final sizes = <String, Object?>{
      if (decoded case {'assets': final List<Object?> assets})
        for (final asset in assets)
          if (asset case {'name': final String name, 'size': final Object size})
            name: size,
    };
    return {
      for (final path in _assets(outDir))
        if (sizes[p.basename(path)] == File(path).lengthSync()) path,
    };
  }

  Future<void> _publish(Version version, String outDir, String notes) async {
    final tag = 'v$version';
    log('==> Publishing $tag');
    try {
      if (!await _releaseExists(tag)) {
        final notesFile = File(p.join(outDir, 'notes.md'))
          ..writeAsStringSync('$notes\n');
        await _ok([
          'gh',
          'release',
          'create',
          tag,
          ..._assets(outDir),
          '--repo',
          options.repo,
          '--verify-tag',
          '--title',
          tag,
          '--notes-file',
          notesFile.path,
          if (version.beta != null) '--prerelease',
        ]);
      } else {
        final present = await _publishedAssets(tag, outDir);
        final missing = _assets(outDir).where((a) => !present.contains(a));
        if (missing.isNotEmpty) {
          await _ok([
            'gh',
            'release',
            'upload',
            tag,
            ...missing,
            '--repo',
            options.repo,
            '--clobber',
          ]);
        }
      }
      final present = await _publishedAssets(tag, outDir);
      if (present.length != _assets(outDir).length) {
        throw const ReleaseRefused('Some assets are missing or truncated.');
      }
    } on ReleaseRefused catch (e) {
      throw ReleaseRefused(
        '${e.message}\n$tag is pushed. Finish with: '
        'dart run tool/release.dart --resume $tag',
      );
    }
    log('Published $tag to ${options.repo}.');
  }

  // --- Resume ---------------------------------------------------------------

  Future<void> _resume(String tag) async {
    final version = Version.tryParse(tag);
    if (version == null || tag != 'v$version') {
      throw ReleaseRefused('Not a release tag: $tag');
    }
    await _fetchAndAuthenticate();
    final commit = await _try([
      'git',
      'rev-parse',
      '-q',
      '--verify',
      '$tag^{commit}',
    ]);
    if (commit.exitCode != 0) {
      throw ReleaseRefused('There is no tag $tag here.');
    }
    final sha = '${commit.stdout}'.trim();
    if (await _ok(['git', 'log', '-1', '--format=%s', sha]) !=
        'chore(release): $tag') {
      throw ReleaseRefused('$tag does not name its release commit.');
    }
    final outDir = p.join(root, 'build', 'release', tag);
    await _verifyArchive(version, outDir);
    final changelog = await _ok(['git', 'show', '$sha:$_changelogPath']);
    final notes = changelogSection(changelog, version);
    if (notes == null) {
      throw ReleaseRefused('No section for $version in $_changelogPath.');
    }
    if (!await _remoteHasTag(tag)) await _push(sha, tag);
    await _publish(version, outDir, notes);
  }
}
