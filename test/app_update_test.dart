import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/app/shell/input/modal_input.dart';
import 'package:switch_launcher/src/app/shell/input/page_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/update_channel.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/update/application/app_update_port.dart';
import 'package:switch_launcher/src/features/update/application/linux_app_update.dart';
import 'package:switch_launcher/src/features/update/application/update_check_store.dart';
import 'package:switch_launcher/src/features/update/models/app_update.dart';
import 'package:switch_launcher/src/features/update/models/bundle_layout.dart';
import 'package:switch_launcher/src/features/update/models/release_notes_state.dart';
import 'package:switch_launcher/src/features/update/models/release_signing.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/update_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

AvailableUpdate _sampleUpdate({
  String version = '0.2.0',
  String tagName = 'v0.2.0',
  String notes = 'Release notes',
  String downloadUrl =
      'https://github.com/Thomas-Sohier/launcher/releases/download/v0.2.0/$kReleaseArchiveName',
  String sha256Url =
      'https://github.com/Thomas-Sohier/launcher/releases/download/v0.2.0/$kReleaseChecksumName',
  int? sizeBytes = 42,
}) => AvailableUpdate(
  version: version,
  tagName: tagName,
  notes: notes,
  downloadUrl: downloadUrl,
  sha256Url: sha256Url,
  sizeBytes: sizeBytes,
);

String _releaseJson({
  required String tagName,
  String body = 'Changes',
  List<Map<String, Object?>>? assets,
}) => jsonEncode({
  'tag_name': tagName,
  'body': body,
  'assets':
      assets ??
      [
        {
          'name': kReleaseArchiveName,
          'browser_download_url':
              'https://github.com/Thomas-Sohier/launcher/releases/download/$tagName/$kReleaseArchiveName',
          'size': 12345,
        },
        {
          'name': kReleaseChecksumName,
          'browser_download_url':
              'https://github.com/Thomas-Sohier/launcher/releases/download/$tagName/$kReleaseChecksumName',
          'size': 102,
        },
      ],
});

Future<void> _writeBundle(
  String dir, {
  String version = '0.2.0',
  String binaryContent = 'new-binary',
  bool includeAssets = true,
}) async {
  await Directory(dir).create(recursive: true);
  for (final entry in kRequiredBundleEntries) {
    if (entry.isDirectory) continue;
    final file = File(p.join(dir, entry.path));
    await file.parent.create(recursive: true);
    await file.writeAsString(switch (entry.path) {
      kEmbedderBinary => binaryContent,
      'VERSION' => '$version\n',
      _ => entry.path,
    });
  }
  if (includeAssets) {
    final assetsDir = Directory(p.join(dir, 'data', 'flutter_assets'));
    await assetsDir.create(recursive: true);
    await File(p.join(assetsDir.path, 'AssetManifest.bin')).writeAsString('ok');
  }
}

Future<({String archivePath, String sha256Hex})> _createTarGz(
  String sourceDir,
  String destArchivePath,
) async {
  final result = await Process.run('tar', [
    '-czf',
    destArchivePath,
    '-C',
    sourceDir,
    '.',
  ]);
  if (result.exitCode != 0) {
    fail('tar failed: ${result.stderr}');
  }
  final digest = await sha256.bind(File(destArchivePath).openRead()).first;
  return (archivePath: destArchivePath, sha256Hex: digest.toString());
}

final class _FakeAppUpdatePort implements AppUpdatePort {
  _FakeAppUpdatePort({
    this.checkResult,
    this.checkError,
    this.onCheck,
    this.onInstall,
  });

  @override
  bool get isSupported => true;
  @override
  String get unsupportedMessage => 'unsupported';
  final AvailableUpdate? checkResult;
  final AppUpdateException? checkError;
  final Future<AvailableUpdate?> Function()? onCheck;
  final Future<void> Function(
    AvailableUpdate update,
    void Function(UpdateInstallStage stage, double? progress)? onProgress,
  )?
  onInstall;

  int checkCalls = 0;
  int installCalls = 0;
  int restartCalls = 0;
  int confirmBootHealthyCalls = 0;

  String? rolledBack;
  final channels = <UpdateChannel>[];

  @override
  Future<String?> rolledBackVersion() async => rolledBack;

  @override
  Future<AvailableUpdate?> checkLatest(
    String currentVersion, {
    UpdateChannel channel = UpdateChannel.stable,
  }) async {
    checkCalls++;
    channels.add(channel);
    if (onCheck != null) return onCheck!();
    if (checkError != null) throw checkError!;
    return checkResult;
  }

  @override
  Future<void> install(
    AvailableUpdate update, {
    void Function(UpdateInstallStage stage, double? progress)? onProgress,
  }) async {
    installCalls++;
    if (onInstall != null) {
      await onInstall!(update, onProgress);
      return;
    }
    onProgress?.call(UpdateInstallStage.downloading, 0.5);
    onProgress?.call(UpdateInstallStage.verifying, null);
    onProgress?.call(UpdateInstallStage.installing, null);
  }

  @override
  Future<void> restart() async {
    restartCalls++;
  }

  @override
  Future<void> confirmBootHealthy() async {
    confirmBootHealthyCalls++;
  }
}

void main() {
  group('AppVersion', () {
    test('parses valid versions with optional v prefix and suffixes', () {
      final v1 = AppVersion.tryParse('v1.2.3');
      expect(v1, const AppVersion(1, 2, 3));
      expect(v1.toString(), '1.2.3');

      final v2 = AppVersion.tryParse('V0.10.2-beta.1+build.42');
      expect(v2, isNotNull);
      expect(v2!.major, 0);
      expect(v2.minor, 10);
      expect(v2.patch, 2);
      expect(v2.preRelease, 'beta.1');
      expect(v2.build, 'build.42');
      expect(v2.toString(), '0.10.2-beta.1+build.42');
    });

    test('returns null for invalid version strings', () {
      expect(AppVersion.tryParse(''), isNull);
      expect(AppVersion.tryParse('1.2'), isNull);
      expect(AppVersion.tryParse('latest'), isNull);
      expect(AppVersion.tryParse('v1.x.3'), isNull);
      expect(AppVersion.tryParse('1.2.3.4'), isNull);
    });

    test('compares major, minor, patch, and prerelease properly', () {
      AppVersion v(String s) => AppVersion.tryParse(s)!;

      expect(v('0.2.0').compareTo(v('0.1.9')), greaterThan(0));
      expect(v('1.0.0').compareTo(v('0.9.9')), greaterThan(0));
      expect(v('0.1.2').compareTo(v('0.1.10')), lessThan(0));
      expect(v('v0.2.0').compareTo(v('0.2.0')), 0);
      expect(v('0.2.0').compareTo(v('0.2.0-rc.1')), greaterThan(0));
      expect(v('0.2.0-alpha.1').compareTo(v('0.2.0-beta.1')), lessThan(0));
      expect(v('0.2.0-beta.2').compareTo(v('0.2.0-beta.10')), lessThan(0));
      expect(v('0.2.0-1').compareTo(v('0.2.0-alpha')), lessThan(0));
    });
  });

  group('UnsupportedAppUpdate', () {
    test(
      'is unsupported, throws AppUpdateException for update methods, and no-ops confirmBootHealthy',
      () async {
        const port = UnsupportedAppUpdate();
        expect(port.isSupported, isFalse);
        await expectLater(
          port.checkLatest('0.1.0'),
          throwsA(isA<AppUpdateException>()),
        );
        await expectLater(
          port.install(_sampleUpdate()),
          throwsA(isA<AppUpdateException>()),
        );
        await expectLater(port.restart(), throwsA(isA<AppUpdateException>()));
        await port.confirmBootHealthy();
      },
    );
  });

  group('LinuxAppUpdate.checkLatest', () {
    test(
      'returns AvailableUpdate for newer release and sends GitHub headers',
      () async {
        Uri? seenUri;
        Map<String, String>? seenHeaders;
        final port = LinuxAppUpdate(
          executablePath: null,
          httpGet: (uri, {headers = const {}}) async {
            seenUri = uri;
            seenHeaders = headers;
            return _releaseJson(tagName: 'v0.2.0', body: 'Added auto-update');
          },
        );

        final update = await port.checkLatest('0.1.0');
        expect(
          seenUri,
          Uri.https(
            'api.github.com',
            '/repos/$kDefaultUpdateRepo/releases/latest',
          ),
        );
        expect(seenHeaders?['Accept'], 'application/vnd.github+json');
        expect(seenHeaders?['User-Agent'], 'switch-launcher/0.1.0');
        expect(
          update,
          const AvailableUpdate(
            version: '0.2.0',
            tagName: 'v0.2.0',
            notes: 'Added auto-update',
            downloadUrl:
                'https://github.com/Thomas-Sohier/launcher/releases/download/v0.2.0/$kReleaseArchiveName',
            sha256Url:
                'https://github.com/Thomas-Sohier/launcher/releases/download/v0.2.0/$kReleaseChecksumName',
            sizeBytes: 12345,
          ),
        );
      },
    );

    test('returns null when latest is same or older', () async {
      final same = LinuxAppUpdate(
        executablePath: null,
        httpGet: (_, {headers = const {}}) async =>
            _releaseJson(tagName: 'v0.1.0'),
      );
      expect(await same.checkLatest('0.1.0'), isNull);

      final older = LinuxAppUpdate(
        executablePath: null,
        httpGet: (_, {headers = const {}}) async =>
            _releaseJson(tagName: 'v0.0.9'),
      );
      expect(await older.checkLatest('0.1.0'), isNull);
    });

    test('throws AppUpdateException when required asset is missing', () async {
      final port = LinuxAppUpdate(
        executablePath: null,
        httpGet: (_, {headers = const {}}) async => _releaseJson(
          tagName: 'v0.2.0',
          assets: [
            {
              'name': kReleaseArchiveName,
              'browser_download_url':
                  'https://github.com/Thomas-Sohier/launcher/releases/download/v0.2.0/$kReleaseArchiveName',
            },
          ],
        ),
      );

      await expectLater(
        port.checkLatest('0.1.0'),
        throwsA(isA<AppUpdateException>()),
      );
    });

    test('propagates HTTP errors as AppUpdateException', () async {
      final port = LinuxAppUpdate(
        executablePath: null,
        httpGet: (_, {headers = const {}}) async =>
            throw const AppUpdateException('HTTP 503'),
      );

      await expectLater(
        port.checkLatest('0.1.0'),
        throwsA(
          isA<AppUpdateException>().having(
            (e) => e.message,
            'message',
            'HTTP 503',
          ),
        ),
      );
    });
  });

  group('LinuxAppUpdate.install', () {
    late Directory tempRoot;
    late String root;
    late String stateDir;
    late String executable;
    final commands = <List<String>>[];

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('app_update_test_');
      root = p.join(tempRoot.path, 'install');
      stateDir = p.join(tempRoot.path, 'state');
      commands.clear();
      await _writeBundle(
        p.join(root, 'versions', '0.1.0'),
        version: '0.1.0',
        binaryContent: 'old-binary',
      );
      await Link(p.join(root, 'current')).create('versions/0.1.0');
      executable = p.join(root, 'versions', '0.1.0', kEmbedderBinary);
    });

    tearDown(() async {
      if (tempRoot.existsSync()) await tempRoot.delete(recursive: true);
    });

    /// A backend serving [source] as the release archive.
    Future<LinuxAppUpdate> serving(
      String source, {
      String? checksum,
      String publicKey = '',
      String? signature,
      String? state,
      LinkSwitcher? switchLink,
      StdinCommandRunner? stdinRunner,
    }) async {
      final tar = await _createTarGz(
        source,
        p.join(tempRoot.path, 'release.tar.gz'),
      );
      return LinuxAppUpdate(
        executablePath: executable,
        stateDir: state ?? stateDir,
        publicKey: publicKey,
        environment: {'HOME': tempRoot.path},
        httpGet: (uri, {headers = const {}}) async => uri.path.endsWith('.sig')
            ? signature!
            : checksum ?? '${tar.sha256Hex}  $kReleaseArchiveName\n',
        httpDownload: (_, dest, {headers = const {}, onProgress}) async {
          await File(tar.archivePath).copy(dest);
          onProgress?.call(50, 100);
        },
        processRunner: (exe, args) async {
          commands.add([exe, ...args]);
          return Process.run(exe, args);
        },
        stdinRunner: stdinRunner,
        switchLink: switchLink,
      );
    }

    Future<String> newBundle({String version = '0.2.0'}) async {
      final source = p.join(tempRoot.path, 'src_$version');
      await _writeBundle(source, version: version);
      return source;
    }

    String link(String name) => Link(p.join(root, name)).targetSync();

    List<String> versions() => Directory(
      p.join(root, 'versions'),
    ).listSync().map((entry) => p.basename(entry.path)).toList()..sort();

    void expectUntouched() {
      expect(link('current'), 'versions/0.1.0');
      expect(Link(p.join(root, 'previous')).existsSync(), isFalse);
      expect(versions(), ['0.1.0']);
      expect(
        File(p.join(stateDir, kUpdatePendingMarker)).existsSync(),
        isFalse,
      );
      expect(
        Directory(root).listSync().map((e) => p.basename(e.path)).toSet(),
        {'current', 'versions'},
      );
    }

    test(
      'installs beside the running version and switches the links',
      () async {
        await _writeBundle(p.join(root, 'versions', '0.0.9'), version: '0.0.9');
        await Directory(
          p.join(root, 'versions', '.staging-old'),
        ).create(recursive: true);
        await Directory(stateDir).create(recursive: true);
        await File(p.join(stateDir, kBootFailuresMarker)).writeAsString('2\n');
        await File(
          p.join(stateDir, kUpdateRolledBackMarker),
        ).writeAsString('0.1.9\n');
        final port = await serving(await newBundle());
        expect(port.isSupported, isTrue);

        final stages = <UpdateInstallStage>[];
        await port.install(
          _sampleUpdate(),
          onProgress: (stage, _) => stages.add(stage),
        );

        expect(link('current'), 'versions/0.2.0');
        expect(link('previous'), 'versions/0.1.0');
        expect(versions(), ['0.1.0', '0.2.0']);
        expect(File(executable).readAsStringSync(), 'old-binary');
        expect(
          File(
            p.join(stateDir, kUpdatePendingMarker),
          ).readAsStringSync().trim(),
          '0.2.0',
        );
        expect(
          File(p.join(stateDir, kBootFailuresMarker)).existsSync(),
          isFalse,
        );
        expect(
          File(p.join(stateDir, kUpdateRolledBackMarker)).existsSync(),
          isFalse,
        );
        expect(commands.where((c) => c.first == 'sync'), isNotEmpty);
        expect(
          stages,
          containsAllInOrder([
            UpdateInstallStage.downloading,
            UpdateInstallStage.verifying,
            UpdateInstallStage.installing,
          ]),
        );

        // The old process must not confirm the version it just installed.
        await port.confirmBootHealthy();
        expect(
          File(p.join(stateDir, kUpdatePendingMarker)).existsSync(),
          isTrue,
        );
      },
    );

    test('rejects a checksum mismatch', () async {
      final port = await serving(
        await newBundle(),
        checksum: '${'0' * 64}  x\n',
      );
      await expectLater(
        port.install(_sampleUpdate()),
        throwsA(
          isA<AppUpdateException>().having(
            (e) => e.message,
            'message',
            'Checksum mismatch',
          ),
        ),
      );
      expectUntouched();
    });

    test('rejects an incomplete bundle', () async {
      final source = p.join(tempRoot.path, 'src');
      await _writeBundle(source, includeAssets: false);
      final port = await serving(source);
      await expectLater(
        port.install(_sampleUpdate()),
        throwsA(
          isA<AppUpdateException>().having(
            (e) => e.message,
            'message',
            contains('data/flutter_assets'),
          ),
        ),
      );
      expectUntouched();
    });

    test('rejects an archive of another version', () async {
      final port = await serving(await newBundle(version: '0.1.5'));
      await expectLater(
        port.install(_sampleUpdate()),
        throwsA(isA<AppUpdateException>()),
      );
      expectUntouched();
    });

    test('undoes the switch when a link cannot be moved', () async {
      final port = await serving(
        await newBundle(),
        switchLink: (path, target) async {
          if (p.basename(path) == 'current' && target.endsWith('0.2.0')) {
            throw const FileSystemException('Simulated failure');
          }
          await LinuxAppUpdate.switchLinkAtomically(path, target);
        },
      );
      await expectLater(
        port.install(_sampleUpdate()),
        throwsA(isA<AppUpdateException>()),
      );
      expectUntouched();
    });

    test('aborts when the pending marker cannot be written', () async {
      final blocked = p.join(tempRoot.path, 'not_a_dir');
      await File(blocked).writeAsString('blocker');
      final port = await serving(await newBundle(), state: blocked);
      await expectLater(
        port.install(_sampleUpdate()),
        throwsA(isA<AppUpdateException>()),
      );
      expectUntouched();
    });

    test('a flat install or a development build is unsupported', () async {
      await _writeBundle(p.join(tempRoot.path, 'flat'));
      final port = LinuxAppUpdate(
        executablePath: p.join(tempRoot.path, 'flat', kEmbedderBinary),
        stateDir: stateDir,
      );
      expect(port.isSupported, isFalse);
      expect(port.unsupportedMessage, contains('install.sh'));
      await expectLater(
        port.install(_sampleUpdate()),
        throwsA(isA<AppUpdateException>()),
      );
      expect(LinuxAppUpdate.installRootOf('/usr/bin/dart'), isNull);
    });

    group('signature', () {
      late String publicKey;
      late String privateKey;

      setUp(() async {
        // A throwaway key, gone with the temp folder.
        privateKey = p.join(tempRoot.path, 'key');
        final made = await Process.run('ssh-keygen', [
          '-q',
          '-t',
          'ed25519',
          '-N',
          '',
          '-f',
          privateKey,
        ]);
        expect(made.exitCode, 0, reason: '${made.stderr}');
        publicKey = File('$privateKey.pub').readAsStringSync().trim();
      });

      Future<({String source, String checksum, String signature})> signed(
        String namespaceVersion,
      ) async {
        final source = await newBundle();
        final tar = await _createTarGz(
          source,
          p.join(tempRoot.path, 'release.tar.gz'),
        );
        final checksum = '${tar.sha256Hex}  $kReleaseArchiveName\n';
        final file = File(p.join(tempRoot.path, 'sums'))
          ..writeAsStringSync(checksum);
        await Process.run('ssh-keygen', [
          '-Y',
          'sign',
          '-f',
          privateKey,
          '-n',
          releaseSignatureNamespace(namespaceVersion),
          file.path,
        ]);
        return (
          source: source,
          checksum: checksum,
          signature: File('${file.path}.sig').readAsStringSync(),
        );
      }

      AvailableUpdate update({bool withSignature = true}) => AvailableUpdate(
        version: '0.2.0',
        tagName: 'v0.2.0',
        notes: '',
        downloadUrl: 'https://example.invalid/a',
        sha256Url: 'https://example.invalid/a.sha256',
        signatureUrl: withSignature
            ? 'https://example.invalid/a.sha256.sig'
            : null,
      );

      Future<LinuxAppUpdate> port(
        ({String source, String checksum, String signature}) release, {
        StdinCommandRunner? stdinRunner,
      }) => serving(
        release.source,
        checksum: release.checksum,
        signature: release.signature,
        publicKey: publicKey,
        stdinRunner: stdinRunner,
      );

      Matcher refused(String message) => throwsA(
        isA<AppUpdateException>().having((e) => e.message, 'message', message),
      );

      test('a valid one installs', () async {
        await (await port(await signed('0.2.0'))).install(update());
        expect(link('current'), 'versions/0.2.0');
      });

      test('a missing one is refused', () async {
        await expectLater(
          (await port(
            await signed('0.2.0'),
          )).install(update(withSignature: false)),
          refused('The release is not signed'),
        );
        expectUntouched();
      });

      test('one of another version is refused', () async {
        await expectLater(
          (await port(await signed('0.1.0'))).install(update()),
          refused('Invalid release signature'),
        );
        expectUntouched();
      });

      test('without ssh-keygen the update is refused', () async {
        await expectLater(
          (await port(
            await signed('0.2.0'),
            stdinRunner: (_, _, _) async =>
                throw const ProcessException('ssh-keygen', []),
          )).install(update()),
          refused('ssh-keygen is needed to verify the release signature'),
        );
        expectUntouched();
      });
    });
  });

  group('LinuxAppUpdate network limits', () {
    test('abandons a stalled download', () {
      fakeAsync((async) {
        // A cancel future made in this zone: fake time never flushes others.
        final chunks = StreamController<List<int>>(
          onCancel: Future<void>.value,
        );
        Object? failure;
        receiveBounded(
          chunks.stream,
          (_) {},
          maxBytes: 100,
        ).catchError((Object e) => failure = e);
        chunks.add([1, 2, 3]);
        async.elapse(const Duration(seconds: 29));
        expect(failure, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(
          failure,
          isA<AppUpdateException>().having(
            (e) => e.message,
            'message',
            'Download stalled',
          ),
        );
        unawaited(chunks.close());
      });
    });

    test('refuses more than the maximum, announced or not', () async {
      await expectLater(
        receiveBounded(
          Stream.fromIterable([List<int>.filled(60, 0), List.filled(60, 0)]),
          (_) {},
          maxBytes: 100,
        ),
        throwsA(isA<AppUpdateException>()),
      );
      await expectLater(
        receiveBounded(
          const Stream.empty(),
          (_) {},
          maxBytes: 100,
          totalBytes: 101,
        ),
        throwsA(isA<AppUpdateException>()),
      );
    });
  });

  group('LinuxAppUpdate releases', () {
    Map<String, Object?> release(String tag, {bool draft = false}) =>
        (jsonDecode(_releaseJson(tagName: tag)) as Map<String, Object?>)
          ..['draft'] = draft;

    test('no published release means up to date', () async {
      final port = LinuxAppUpdate(
        executablePath: null,
        httpGet: (_, {headers = const {}}) async =>
            throw const AppUpdateHttpException('HTTP 404', 404),
      );
      expect(await port.checkLatest('0.1.0'), isNull);
      expect(
        await port.checkLatest('0.1.0', channel: UpdateChannel.beta),
        isNull,
      );
    });

    test('beta takes the highest version that is not a draft', () async {
      Uri? seen;
      final port = LinuxAppUpdate(
        executablePath: null,
        httpGet: (uri, {headers = const {}}) async {
          seen = uri;
          return jsonEncode([
            release('v0.2.0'),
            release('v0.3.0-beta.2'),
            release('v0.3.0-beta.10'),
            release('v0.9.0', draft: true),
          ]);
        },
      );
      final update = await port.checkLatest(
        '0.1.0',
        channel: UpdateChannel.beta,
      );
      expect(update?.version, '0.3.0-beta.10');
      expect(seen?.path, '/repos/$kDefaultUpdateRepo/releases');
    });

    test('cuts long notes and finds the signature', () async {
      final json =
          jsonDecode(_releaseJson(tagName: 'v0.2.0', body: 'x' * 9000))
              as Map<String, Object?>;
      (json['assets']! as List<Object?>).add({
        'name': kReleaseSignatureName,
        'browser_download_url': 'https://example.invalid/sig',
      });
      final port = LinuxAppUpdate(
        executablePath: null,
        httpGet: (_, {headers = const {}}) async => jsonEncode(json),
      );
      final update = await port.checkLatest('0.1.0');
      expect(update!.notes.length, kMaxReleaseNotesLength + 1);
      expect(update.signatureUrl, 'https://example.invalid/sig');
    });
  });

  group('LinuxAppUpdate.confirmBootHealthy', () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('app_update_boot_ok_');
    });

    tearDown(() async {
      if (tempRoot.existsSync()) await tempRoot.delete(recursive: true);
    });

    test(
      'removes update_pending and boot_failures and writes boot_ok',
      () async {
        final stateDir = p.join(tempRoot.path, 'state');
        await Directory(stateDir).create(recursive: true);
        final pendingFile = File(p.join(stateDir, kUpdatePendingMarker));
        final failuresFile = File(p.join(stateDir, kBootFailuresMarker));
        final bootOkFile = File(p.join(stateDir, kBootOkMarker));
        await pendingFile.writeAsString('0.2.0\n');
        await failuresFile.writeAsString('1\n');

        final port = LinuxAppUpdate(executablePath: null, stateDir: stateDir);
        await port.confirmBootHealthy();

        expect(pendingFile.existsSync(), isFalse);
        expect(failuresFile.existsSync(), isFalse);
        expect(bootOkFile.readAsStringSync().trim(), isNotEmpty);
      },
    );

    test('refreshes only the integration files already there', () async {
      final home = tempRoot.path;
      final root = p.join(home, 'root');
      final share = p.join(root, 'versions', '0.2.0', 'share');
      File(p.join(share, 'ogui-steam'))
        ..createSync(recursive: true)
        ..writeAsStringSync('new session');
      File(
        p.join(share, 'switch-launcher.desktop'),
      ).writeAsStringSync('new entry');
      final icon = File(p.join(home, 'Desktop', 'switch-launcher.desktop'))
        ..createSync(recursive: true)
        ..writeAsStringSync('old entry');
      await Process.run('chmod', ['755', icon.path]);
      final stateDir = p.join(home, 'state');
      File(p.join(stateDir, kUpdatePendingMarker))
        ..createSync(recursive: true)
        ..writeAsStringSync('0.2.0\n');

      final port = LinuxAppUpdate(
        executablePath: p.join(root, 'versions', '0.2.0', kEmbedderBinary),
        stateDir: stateDir,
        environment: {'HOME': home},
        processRunner: (exe, args) async => exe == 'xdg-user-dir'
            ? ProcessResult(0, 1, '', '')
            : await Process.run(exe, args),
      );
      await port.confirmBootHealthy();

      expect(icon.readAsStringSync(), 'new entry');
      expect(icon.statSync().mode & 0x49, isNonZero);
      expect(
        Directory(p.join(home, '.config')).existsSync(),
        isFalse,
        reason: 'no session file was there',
      );
    });

    test('is best-effort on write errors', () async {
      final blocked = p.join(tempRoot.path, 'not_a_dir');
      await File(blocked).writeAsString('blocker');
      await LinuxAppUpdate(
        executablePath: null,
        stateDir: blocked,
      ).confirmBootHealthy();
    });
  });

  group('passive badge', () {
    Future<bool> badge({
      required String cached,
      String? rolledBack,
      UpdateChannel channel = UpdateChannel.stable,
    }) async {
      final now = DateTime.utc(2026, 12, 25);
      final port = _FakeAppUpdatePort()..rolledBack = rolledBack;
      final container = ProviderContainer(
        overrides: [
          appUpdatePortProvider.overrideWithValue(port),
          clockProvider.overrideWithValue(() => now),
          updateCheckStoreProvider.overrideWithValue(
            MemoryUpdateCheckStore(
              UpdateCheckState(
                lastCheckedAt: now,
                availableVersion: cached,
                channel: channel,
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(appUpdateProvider.notifier).checkIfDue();
      return container.read(hasUpdateAvailableProvider);
    }

    test('lights only for a newer, not rolled back, cached version', () async {
      expect(await badge(cached: '99.0.0'), isTrue);
      expect(await badge(cached: '0.0.1'), isFalse);
      expect(await badge(cached: '99.0.0', rolledBack: '99.0.0'), isFalse);
      // Checked on another channel: ignored, and checked again.
      expect(
        await badge(cached: '99.0.0', channel: UpdateChannel.beta),
        isFalse,
      );
    });

    test('a manual check asks the chosen channel', () async {
      final port = _FakeAppUpdatePort();
      final container = ProviderContainer(
        overrides: [
          appUpdatePortProvider.overrideWithValue(port),
          settingsProvider.overrideWithValue(
            const Settings(updateChannel: UpdateChannel.beta),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(appUpdateProvider.notifier).checkForUpdate();
      expect(port.channels, [UpdateChannel.beta]);
    });

    test('update_channel is read with a safe default', () {
      expect(Settings.fromMap(const {}).updateChannel, UpdateChannel.stable);
      expect(
        Settings.fromMap(const {'update_channel': 'nightly'}).updateChannel,
        UpdateChannel.stable,
      );
      final beta = Settings.fromMap(const {'update_channel': 'beta'});
      expect(beta.updateChannel, UpdateChannel.beta);
      expect(beta.toMap()['update_channel'], 'beta');
    });
  });

  group('LinuxAppUpdate.restart', () {
    test('restarts gamescope service when active', () async {
      final calls = <List<String>>[];
      final port = LinuxAppUpdate(
        executablePath: null,
        processRunner: (exe, args) async {
          calls.add([exe, ...args]);
          if (args.contains('is-active') &&
              args.last == 'gamescope-session-plus@ogui-steam.service') {
            return ProcessResult(0, 0, '', '');
          }
          return ProcessResult(0, 0, '', '');
        },
      );

      await port.restart();
      expect(calls, [
        [
          'systemctl',
          '--user',
          'is-active',
          '--quiet',
          'gamescope-session-plus@ogui-steam.service',
        ],
        [
          'systemctl',
          '--user',
          'restart',
          'gamescope-session-plus@ogui-steam.service',
        ],
      ]);
    });

    test(
      'falls back to switch-launcher.service when gamescope is inactive',
      () async {
        final calls = <List<String>>[];
        final port = LinuxAppUpdate(
          executablePath: null,
          processRunner: (exe, args) async {
            calls.add([exe, ...args]);
            if (args.contains('is-active') &&
                args.last == 'switch-launcher.service') {
              return ProcessResult(0, 0, '', '');
            }
            if (args.contains('is-active')) {
              return ProcessResult(0, 3, '', '');
            }
            return ProcessResult(0, 0, '', '');
          },
        );

        await port.restart();
        expect(calls.last, [
          'systemctl',
          '--user',
          'restart',
          'switch-launcher.service',
        ]);
      },
    );

    test('throws AppUpdateException when neither service is active', () async {
      final port = LinuxAppUpdate(
        executablePath: null,
        processRunner: (_, __) async => ProcessResult(0, 3, '', ''),
      );

      await expectLater(port.restart(), throwsA(isA<AppUpdateException>()));
    });

    test('throws AppUpdateException when systemctl restart fails', () async {
      final port = LinuxAppUpdate(
        executablePath: null,
        processRunner: (_, args) async {
          if (args.contains('is-active')) return ProcessResult(0, 0, '', '');
          return ProcessResult(0, 1, '', 'permission denied');
        },
      );

      await expectLater(
        port.restart(),
        throwsA(
          isA<AppUpdateException>().having(
            (e) => e.message,
            'message',
            contains('permission denied'),
          ),
        ),
      );
    });
  });

  group('AppUpdateNotifier', () {
    test('checkOrInstall runs check -> install -> restart lifecycle', () async {
      final update = _sampleUpdate();
      final fake = _FakeAppUpdatePort(checkResult: update);
      final container = ProviderContainer(
        overrides: [appUpdatePortProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);

      expect(container.read(appUpdateProvider), const AppUpdateIdle());

      await container.read(appUpdateProvider.notifier).checkOrInstall();
      expect(container.read(appUpdateProvider), AppUpdateAvailable(update));
      expect(fake.checkCalls, 1);
      expect(fake.installCalls, 0);

      await container.read(appUpdateProvider.notifier).checkOrInstall();
      expect(fake.installCalls, 1);
      expect(fake.restartCalls, 1);
      expect(
        container.read(appUpdateProvider),
        AppUpdateInstalling(update, stage: UpdateInstallStage.restarting),
      );
    });

    test(
      'checkOrInstall sets AppUpdateUpToDate when no update exists',
      () async {
        final fake = _FakeAppUpdatePort();
        final container = ProviderContainer(
          overrides: [appUpdatePortProvider.overrideWithValue(fake)],
        );
        addTearDown(container.dispose);

        await container.read(appUpdateProvider.notifier).checkOrInstall();
        expect(container.read(appUpdateProvider), const AppUpdateUpToDate());
      },
    );

    test('guards against concurrent checkOrInstall calls', () async {
      final fake = _FakeAppUpdatePort(
        onCheck: () async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return null;
        },
      );
      final container = ProviderContainer(
        overrides: [appUpdatePortProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(appUpdateProvider.notifier);
      final first = notifier.checkOrInstall();
      final second = notifier.checkOrInstall();
      await Future.wait([first, second]);

      expect(fake.checkCalls, 1);
      expect(container.read(appUpdateProvider), const AppUpdateUpToDate());
    });

    test(
      'preserves update on install error, shows error toast, and allows retry',
      () async {
        final update = _sampleUpdate();
        var shouldFail = true;
        final fake = _FakeAppUpdatePort(
          checkResult: update,
          onInstall: (_, __) async {
            if (shouldFail) throw const AppUpdateException('Checksum mismatch');
          },
        );
        final container = ProviderContainer(
          overrides: [appUpdatePortProvider.overrideWithValue(fake)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(appUpdateProvider.notifier);
        await notifier.checkOrInstall();
        await notifier.checkOrInstall();

        expect(
          container.read(appUpdateProvider),
          AppUpdateError('Checksum mismatch', update: update),
        );
        final toast = container.read(toastProvider);
        expect(toast, isNotNull);
        expect(toast!.isError, isTrue);
        expect(toast.message, contains('Checksum mismatch'));

        // Retrying via checkOrInstall skips check and retries install directly.
        shouldFail = false;
        await notifier.checkOrInstall();
        expect(fake.checkCalls, 1);
        expect(fake.installCalls, 2);
        expect(fake.restartCalls, 1);
      },
    );

    test('check error shows error toast without attached update', () async {
      final fake = _FakeAppUpdatePort(
        checkError: const AppUpdateException('Network unreachable'),
      );
      final container = ProviderContainer(
        overrides: [appUpdatePortProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);

      await container.read(appUpdateProvider.notifier).checkOrInstall();
      expect(
        container.read(appUpdateProvider),
        const AppUpdateError('Network unreachable'),
      );
      final toast = container.read(toastProvider);
      expect(toast, isNotNull);
      expect(toast!.isError, isTrue);
      expect(toast.message, contains('Network unreachable'));
    });

    test('translates AppUpdateException message in French error toast', () async {
      final container = ProviderContainer(
        overrides: [
          appUpdatePortProvider.overrideWithValue(const UnsupportedAppUpdate()),
          settingsProvider.overrideWithValue(const Settings(language: 'fr')),
        ],
      );
      addTearDown(container.dispose);

      await container.read(appUpdateProvider.notifier).checkOrInstall();
      final toast = container.read(toastProvider);
      expect(toast, isNotNull);
      expect(toast!.isError, isTrue);
      expect(
        toast.message,
        'Échec de la mise à jour : Mises à jour indisponibles sur cette installation',
      );
    });
  });

  group('Settings › System › Software update integration', () {
    String summary(AppUpdateState state, AppStrings strings) =>
        appUpdateSummary(
          SettingsView(
            guideBinding: Binding.defaultGuide,
            gamepadCount: 0,
            appUpdate: state,
          ),
          const Settings(),
          strings,
        );

    test('appUpdateSummary formats every state in EN and FR', () {
      const en = AppStrings('en');
      const fr = AppStrings('fr');
      final update = _sampleUpdate();

      expect(summary(const AppUpdateIdle(), en), 'Check for updates');
      expect(summary(const AppUpdateIdle(), fr), 'Rechercher');
      expect(summary(const AppUpdateChecking(), en), 'Checking…');
      expect(summary(const AppUpdateChecking(), fr), 'Recherche…');
      expect(summary(const AppUpdateUpToDate(), en), 'Up to date');
      expect(summary(const AppUpdateUpToDate(), fr), 'À jour');
      expect(summary(AppUpdateAvailable(update), en), 'Install v0.2.0');
      expect(summary(AppUpdateAvailable(update), fr), 'Installer v0.2.0');
      expect(
        summary(
          AppUpdateInstalling(
            update,
            stage: UpdateInstallStage.downloading,
            progress: 0.42,
          ),
          en,
        ),
        'Downloading… 42 %',
      );
      expect(
        summary(
          AppUpdateInstalling(
            update,
            stage: UpdateInstallStage.downloading,
            progress: 0.42,
          ),
          fr,
        ),
        'Téléchargement… 42 %',
      );
      expect(
        summary(
          AppUpdateInstalling(update, stage: UpdateInstallStage.downloading),
          en,
        ),
        'Downloading…',
      );
      expect(
        summary(
          AppUpdateInstalling(update, stage: UpdateInstallStage.downloading),
          fr,
        ),
        'Téléchargement…',
      );
      expect(
        summary(
          AppUpdateInstalling(update, stage: UpdateInstallStage.verifying),
          en,
        ),
        'Verifying…',
      );
      expect(
        summary(
          AppUpdateInstalling(update, stage: UpdateInstallStage.verifying),
          fr,
        ),
        'Vérification…',
      );
      expect(
        summary(
          AppUpdateInstalling(update, stage: UpdateInstallStage.installing),
          en,
        ),
        'Installing…',
      );
      expect(
        summary(
          AppUpdateInstalling(update, stage: UpdateInstallStage.installing),
          fr,
        ),
        'Installation…',
      );
      expect(
        summary(
          AppUpdateInstalling(update, stage: UpdateInstallStage.restarting),
          en,
        ),
        'Restarting…',
      );
      expect(
        summary(
          AppUpdateInstalling(update, stage: UpdateInstallStage.restarting),
          fr,
        ),
        'Redémarrage…',
      );
      expect(summary(const AppUpdateError('boom'), en), 'Retry');
      expect(summary(const AppUpdateError('boom'), fr), 'Réessayer');
      expect(
        summary(AppUpdateError('boom', update: update), en),
        'Install v0.2.0',
      );
      expect(
        summary(AppUpdateError('boom', update: update), fr),
        'Installer v0.2.0',
      );
    });

    test(
      'row sits right after Update channel and pressing A drives checkOrInstall',
      () async {
        final systemCat = kSettingsSchema.firstWhere(
          (cat) => cat.title == 'System',
        );
        final systemIndex = kSettingsSchema.indexOf(systemCat);
        final channelIndex = systemCat.rows.indexWhere(
          (r) => r.label == 'Update channel',
        );
        final updateRowIndex = systemCat.rows.indexWhere(
          (r) => r.label == 'Software update',
        );
        expect(updateRowIndex, channelIndex + 1);
        final updateRow = systemCat.rows[updateRowIndex];
        expect(updateRow.action, SettingsRowAction.checkOrInstallUpdate);
        expect(updateRow.isCommand, isTrue);

        final checkGate = Completer<AvailableUpdate?>();
        final installGate = Completer<void>();
        final update = _sampleUpdate();
        final fake = _FakeAppUpdatePort(
          onCheck: () => checkGate.future,
          onInstall: (_, onProgress) async {
            onProgress?.call(UpdateInstallStage.downloading, 0.42);
            await installGate.future;
            onProgress?.call(UpdateInstallStage.installing, null);
          },
        );
        final container = ProviderContainer(
          overrides: [appUpdatePortProvider.overrideWithValue(fake)],
        );
        addTearDown(container.dispose);

        final ref = container.read(_testRefProvider);
        final input = SettingsInput(ref, _NoopRoutes());
        container.read(settingsNavProvider.notifier)
          ..selectCategory(systemIndex)
          ..intoContent()
          ..selectRow(updateRowIndex);

        String currentLabel() => updateRow.value!(
          container.read(settingsViewProvider),
          const Settings(),
          const AppStrings('en'),
        );

        expect(currentLabel(), 'Check for updates');

        // First A starts checking.
        input.handle(NavKey.a);
        expect(currentLabel(), 'Checking…');

        checkGate.complete(update);
        await pumpEventQueue();
        expect(currentLabel(), 'Install v0.2.0');

        // Second A shows the notes; A there starts the installation.
        input.handle(NavKey.a);
        await pumpEventQueue();
        expect(fake.installCalls, 0);
        final notes = container.read(modalProvider)! as ReleaseNotesState;
        ReleaseNotesInput(ref).handle(NavKey.a, notes);
        expect(container.read(modalProvider), isNull);
        await pumpEventQueue();
        expect(currentLabel(), 'Downloading… 42 %');

        installGate.complete();
        await pumpEventQueue();
        expect(currentLabel(), 'Restarting…');
        expect(fake.checkCalls, 1);
        expect(fake.installCalls, 1);
        expect(fake.restartCalls, 1);
      },
    );
  });
}

final _testRefProvider = Provider<Ref>((ref) => ref);

class _NoopRoutes implements ShellRoutes {
  @override
  void openSettings() {}

  @override
  void leaveSettings() {}

  @override
  void openControllers() {}

  @override
  void leaveControllers() {}

  @override
  void openGameConfig({required CatalogApplication game}) {}

  @override
  void expandGameConfig() {}
  @override
  void leaveGameConfig() {}
}
