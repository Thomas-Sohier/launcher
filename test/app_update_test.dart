import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/app/shell/input/page_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/update/application/app_update_port.dart';
import 'package:switch_launcher/src/features/update/application/linux_app_update.dart';
import 'package:switch_launcher/src/features/update/models/app_update.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/update_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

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
  String binaryContent = 'new-binary',
  bool includeAssets = true,
  bool includeDaemon = false,
  bool includeStartScript = false,
  String startScriptContent = '#!/bin/sh\necho new\n',
}) async {
  final root = Directory(dir);
  await root.create(recursive: true);
  final files = <String, String>{
    'switch_launcher_embedder': binaryContent,
    'lib/libflutter_engine.so': 'engine',
    'lib/libapp.so': 'app',
    'data/icudtl.dat': 'icu',
    if (includeDaemon) 'bin/switch-launcherd': 'new-daemon',
    if (includeStartScript) 'start-embedder.sh': startScriptContent,
  };
  for (final entry in files.entries) {
    final file = File(p.join(dir, entry.key));
    await file.parent.create(recursive: true);
    await file.writeAsString(entry.value);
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

  @override
  Future<AvailableUpdate?> checkLatest(String currentVersion) async {
    checkCalls++;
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
          installDir: null,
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
        installDir: null,
        httpGet: (_, {headers = const {}}) async =>
            _releaseJson(tagName: 'v0.1.0'),
      );
      expect(await same.checkLatest('0.1.0'), isNull);

      final older = LinuxAppUpdate(
        installDir: null,
        httpGet: (_, {headers = const {}}) async =>
            _releaseJson(tagName: 'v0.0.9'),
      );
      expect(await older.checkLatest('0.1.0'), isNull);
    });

    test('throws AppUpdateException when required asset is missing', () async {
      final port = LinuxAppUpdate(
        installDir: null,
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
        installDir: null,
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

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('app_update_test_');
    });

    tearDown(() async {
      if (tempRoot.existsSync()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test(
      'installs bundle, verifies SHA-256, preserves start-embedder.sh, keeps .prev, writes update_pending, and updates daemon',
      () async {
        final installDir = p.join(tempRoot.path, 'install');
        final stateDir = p.join(tempRoot.path, 'state');
        final daemonPath = p.join(tempRoot.path, 'bin', 'switch-launcherd');
        final bundleSrc = p.join(tempRoot.path, 'src_bundle');
        final archiveFile = p.join(tempRoot.path, 'release.tar.gz');

        await _writeBundle('$installDir.prev', binaryContent: 'ancient-binary');
        await _writeBundle(
          installDir,
          binaryContent: 'old-binary',
          includeStartScript: true,
          startScriptContent: '#!/bin/sh\necho preserved\n',
        );
        await Directory(stateDir).create(recursive: true);
        await File(p.join(stateDir, kBootFailuresMarker)).writeAsString('2\n');
        await File(daemonPath).parent.create(recursive: true);
        await File(daemonPath).writeAsString('old-daemon');

        await _writeBundle(bundleSrc, includeDaemon: true);
        final tar = await _createTarGz(bundleSrc, archiveFile);

        final stages = <(UpdateInstallStage, double?)>[];
        final commands = <List<String>>[];
        final port = LinuxAppUpdate(
          installDir: installDir,
          daemonBinPath: daemonPath,
          stateDir: stateDir,
          httpGet: (_, {headers = const {}}) async =>
              '${tar.sha256Hex}  $kReleaseArchiveName\n',
          httpDownload: (_, dest, {headers = const {}, onProgress}) async {
            await File(tar.archivePath).copy(dest);
            onProgress?.call(50, 100);
            onProgress?.call(100, 100);
          },
          processRunner: (exe, args) async {
            commands.add([exe, ...args]);
            return Process.run(exe, args);
          },
        );

        expect(port.isSupported, isTrue);
        await port.install(
          _sampleUpdate(),
          onProgress: (stage, progress) => stages.add((stage, progress)),
        );

        expect(
          File(
            p.join(installDir, 'switch_launcher_embedder'),
          ).readAsStringSync(),
          'new-binary',
        );
        expect(
          File(p.join(installDir, 'start-embedder.sh')).readAsStringSync(),
          '#!/bin/sh\necho preserved\n',
        );
        expect(File(daemonPath).readAsStringSync(), 'new-daemon');
        expect(Directory('$installDir.prev').existsSync(), isTrue);
        expect(
          File(
            p.join('$installDir.prev', 'switch_launcher_embedder'),
          ).readAsStringSync(),
          'old-binary',
        );
        expect(Directory('$installDir.new').existsSync(), isFalse);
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

        // Verify executable bit on preserved script.
        final scriptStat = File(
          p.join(installDir, 'start-embedder.sh'),
        ).statSync();
        expect(scriptStat.mode & 0x49, isNonZero);

        expect(
          stages.map((s) => s.$1),
          containsAllInOrder([
            UpdateInstallStage.downloading,
            UpdateInstallStage.verifying,
            UpdateInstallStage.installing,
          ]),
        );
        expect(commands.any((c) => c.first == 'tar'), isTrue);
      },
    );

    test(
      'rejects checksum mismatch and leaves existing install untouched',
      () async {
        final installDir = p.join(tempRoot.path, 'install');
        final stateDir = p.join(tempRoot.path, 'state');
        final bundleSrc = p.join(tempRoot.path, 'src_bundle');
        final archiveFile = p.join(tempRoot.path, 'release.tar.gz');

        await _writeBundle(installDir, binaryContent: 'old-binary');
        await _writeBundle(bundleSrc);
        await _createTarGz(bundleSrc, archiveFile);

        final port = LinuxAppUpdate(
          installDir: installDir,
          stateDir: stateDir,
          httpGet: (_, {headers = const {}}) async =>
              '${'0' * 64}  $kReleaseArchiveName\n',
          httpDownload: (_, dest, {headers = const {}, onProgress}) async {
            await File(archiveFile).copy(dest);
          },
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
        expect(
          File(
            p.join(installDir, 'switch_launcher_embedder'),
          ).readAsStringSync(),
          'old-binary',
        );
        expect(Directory('$installDir.new').existsSync(), isFalse);
        expect(
          File(p.join(stateDir, kUpdatePendingMarker)).existsSync(),
          isFalse,
        );
      },
    );

    test(
      'rejects incomplete bundle and leaves existing install untouched',
      () async {
        final installDir = p.join(tempRoot.path, 'install');
        final stateDir = p.join(tempRoot.path, 'state');
        final bundleSrc = p.join(tempRoot.path, 'src_bundle');
        final archiveFile = p.join(tempRoot.path, 'release.tar.gz');

        await _writeBundle(installDir, binaryContent: 'old-binary');
        await _writeBundle(bundleSrc, includeAssets: false);
        final tar = await _createTarGz(bundleSrc, archiveFile);

        final port = LinuxAppUpdate(
          installDir: installDir,
          stateDir: stateDir,
          httpGet: (_, {headers = const {}}) async =>
              '${tar.sha256Hex}  $kReleaseArchiveName\n',
          httpDownload: (_, dest, {headers = const {}, onProgress}) async {
            await File(tar.archivePath).copy(dest);
          },
        );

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
        expect(
          File(
            p.join(installDir, 'switch_launcher_embedder'),
          ).readAsStringSync(),
          'old-binary',
        );
        expect(Directory('$installDir.new').existsSync(), isFalse);
        expect(
          File(p.join(stateDir, kUpdatePendingMarker)).existsSync(),
          isFalse,
        );
      },
    );

    test('rolls back to previous install when second rename fails', () async {
      final installDir = p.join(tempRoot.path, 'install');
      final stateDir = p.join(tempRoot.path, 'state');
      final bundleSrc = p.join(tempRoot.path, 'src_bundle');
      final archiveFile = p.join(tempRoot.path, 'release.tar.gz');

      await _writeBundle(installDir, binaryContent: 'old-binary');
      await _writeBundle(bundleSrc);
      final tar = await _createTarGz(bundleSrc, archiveFile);

      var renameCalls = 0;
      final port = LinuxAppUpdate(
        installDir: installDir,
        stateDir: stateDir,
        httpGet: (_, {headers = const {}}) async =>
            '${tar.sha256Hex}  $kReleaseArchiveName\n',
        httpDownload: (_, dest, {headers = const {}, onProgress}) async {
          await File(tar.archivePath).copy(dest);
        },
        renameDirectory: (from, to) async {
          renameCalls++;
          if (renameCalls == 2) {
            throw const FileSystemException('Simulated rename failure');
          }
          await Directory(from).rename(to);
        },
      );

      await expectLater(
        port.install(_sampleUpdate()),
        throwsA(isA<AppUpdateException>()),
      );
      expect(
        renameCalls,
        3,
      ); // move to .prev, fail new, rollback .prev -> installDir
      expect(
        File(p.join(installDir, 'switch_launcher_embedder')).readAsStringSync(),
        'old-binary',
      );
      expect(Directory('$installDir.prev').existsSync(), isFalse);
      expect(Directory('$installDir.new').existsSync(), isFalse);
      expect(
        File(p.join(stateDir, kUpdatePendingMarker)).existsSync(),
        isFalse,
      );
    });
  });

  group('LinuxAppUpdate.confirmBootHealthy', () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('app_update_boot_ok_');
    });

    tearDown(() async {
      if (tempRoot.existsSync()) {
        await tempRoot.delete(recursive: true);
      }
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

        final port = LinuxAppUpdate(installDir: null, stateDir: stateDir);
        await port.confirmBootHealthy();

        expect(pendingFile.existsSync(), isFalse);
        expect(failuresFile.existsSync(), isFalse);
        expect(bootOkFile.existsSync(), isTrue);
        expect(bootOkFile.readAsStringSync().trim(), isNotEmpty);
      },
    );

    test(
      'creates missing state directory and is best-effort on write errors',
      () async {
        final missingStateDir = p.join(tempRoot.path, 'nested', 'state');
        final port = LinuxAppUpdate(
          installDir: null,
          stateDir: missingStateDir,
        );
        await port.confirmBootHealthy();
        expect(
          File(p.join(missingStateDir, kBootOkMarker)).existsSync(),
          isTrue,
        );

        // A regular file at stateDir causes directory creation to fail;
        // confirmBootHealthy must swallow and log without throwing.
        final blockedPath = p.join(tempRoot.path, 'not_a_dir');
        await File(blockedPath).writeAsString('blocker');
        final blockedPort = LinuxAppUpdate(
          installDir: null,
          stateDir: blockedPath,
        );
        await blockedPort.confirmBootHealthy();
      },
    );
  });

  group('LinuxAppUpdate.restart', () {
    test('restarts gamescope service when active', () async {
      final calls = <List<String>>[];
      final port = LinuxAppUpdate(
        installDir: null,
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
          installDir: null,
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
        installDir: null,
        processRunner: (_, __) async => ProcessResult(0, 3, '', ''),
      );

      await expectLater(port.restart(), throwsA(isA<AppUpdateException>()));
    });

    test('throws AppUpdateException when systemctl restart fails', () async {
      final port = LinuxAppUpdate(
        installDir: null,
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
      'row sits right after Version and pressing A drives checkOrInstall',
      () async {
        final systemCat = kSettingsSchema.firstWhere(
          (cat) => cat.title == 'System',
        );
        final systemIndex = kSettingsSchema.indexOf(systemCat);
        final versionIndex = systemCat.rows.indexWhere(
          (r) => r.label == 'Version',
        );
        final updateRowIndex = systemCat.rows.indexWhere(
          (r) => r.label == 'Software update',
        );
        expect(updateRowIndex, versionIndex + 1);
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

        // Second A starts downloading and installing.
        input.handle(NavKey.a);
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
  void leaveGameConfig() {}
}
