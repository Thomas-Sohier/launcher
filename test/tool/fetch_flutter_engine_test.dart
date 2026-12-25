import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../tool/fetch_flutter_engine.dart';

void main() {
  group('parseFetchArgs', () {
    test('uses sensible defaults', () {
      final options = parseFetchArgs(const <String>[]);
      expect(options.modes, <EngineMode>[EngineMode.release]);
      expect(options.outputRoot, p.join('build', 'flutter_engine'));
      expect(options.dryRun, isFalse);
      expect(options.printUrls, isFalse);
      expect(options.noDownload, isFalse);
      expect(options.force, isFalse);
      expect(options.showHelp, isFalse);
    });

    test('parses --mode=all and flags', () {
      final options = parseFetchArgs(const <String>[
        '--mode=all',
        '--dry-run',
        '--print-urls',
        '--no-download',
        '--force',
        '--out=/tmp/engine',
        '--flutter-root',
        '/opt/flutter',
        '--engine-version=06a2e2a110089dff50fe635cffd2a61e1b24fbcd',
      ]);
      expect(options.modes, EngineMode.values);
      expect(options.dryRun, isTrue);
      expect(options.printUrls, isTrue);
      expect(options.noDownload, isTrue);
      expect(options.force, isTrue);
      expect(options.outputRoot, '/tmp/engine');
      expect(options.flutterRootOverride, '/opt/flutter');
      expect(
        options.engineVersionOverride,
        '06a2e2a110089dff50fe635cffd2a61e1b24fbcd',
      );
    });

    test('rejects unknown flags and invalid modes', () {
      expect(
        () => parseFetchArgs(const <String>['--bogus']),
        throwsFormatException,
      );
      expect(
        () => parseFetchArgs(const <String>['--mode', 'ship']),
        throwsFormatException,
      );
      expect(
        () => parseFetchArgs(const <String>['--out']),
        throwsFormatException,
      );
    });
  });

  group('resolveFlutterRoot', () {
    test('prefers CLI override over FLUTTER_ROOT and HOME', () {
      final existing = <String>{
        p.normalize('/custom/flutter'),
        p.normalize('/env/flutter'),
        p.normalize('/home/dev/flutter'),
      };
      final resolved = resolveFlutterRoot(
        overridePath: '/custom/flutter',
        environment: const <String, String>{
          'FLUTTER_ROOT': '/env/flutter',
          'HOME': '/home/dev',
        },
        directoryExists: existing.contains,
      );
      expect(resolved, p.normalize('/custom/flutter'));
    });

    test('falls back to PATH executable when env vars are absent', () {
      final existing = <String>{p.normalize('/sdk/flutter')};
      final resolved = resolveFlutterRoot(
        environment: const <String, String>{},
        directoryExists: existing.contains,
        whichResolver: (executable, env) => '/usr/local/bin/flutter',
        resolveSymbolicLinks: (_) => '/sdk/flutter/bin/flutter',
      );
      expect(resolved, p.normalize('/sdk/flutter'));
    });
  });

  group('engineEmbedderUrls', () {
    test('builds expected URLs per mode', () {
      const rev = '06a2e2a110089dff50fe635cffd2a61e1b24fbcd';
      expect(engineEmbedderUrls(revision: rev, mode: EngineMode.debug), <
        String
      >[
        'https://storage.googleapis.com/flutter_infra_release/flutter/$rev/linux-x64/linux-x64-embedder',
        'https://storage.googleapis.com/flutter_infra_release/flutter/$rev/linux-x64/linux-x64-embedder.zip',
      ]);
      expect(
        engineEmbedderUrls(
          revision: rev,
          mode: EngineMode.release,
          storageBaseUrl: 'https://mirror.example.com/',
        ),
        <String>[
          'https://mirror.example.com/flutter_infra_release/flutter/$rev/linux-x64-release/linux-x64-embedder',
          'https://mirror.example.com/flutter_infra_release/flutter/$rev/linux-x64-release/linux-x64-embedder.zip',
        ],
      );
    });
  });

  group('fetchEngine', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('fetch_engine_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    String writeFakeFlutterSdk(String revision) {
      final sdkDir = Directory(p.join(tempDir.path, 'flutter'));
      File(p.join(sdkDir.path, 'bin', 'internal', 'engine.version'))
        ..createSync(recursive: true)
        ..writeAsStringSync('$revision\n');
      return sdkDir.path;
    }

    test('reads engine revision and copies complete local cache', () async {
      const rev = '06a2e2a110089dff50fe635cffd2a61e1b24fbcd';
      final sdkRoot = writeFakeFlutterSdk(rev);
      final localCache = Directory(
        p.join(
          sdkRoot,
          'bin',
          'cache',
          'artifacts',
          'engine',
          'linux-x64-release',
        ),
      )..createSync(recursive: true);
      File(
        p.join(localCache.path, 'flutter_embedder.h'),
      ).writeAsStringSync('// header');
      File(
        p.join(localCache.path, 'libflutter_engine.so'),
      ).writeAsStringSync('so-bytes');

      final outRoot = p.join(tempDir.path, 'out');
      final results = await fetchEngine(
        options: FetchEngineOptions(
          modes: const <EngineMode>[EngineMode.release],
          outputRoot: outRoot,
          noDownload: true,
        ),
        environment: <String, String>{'FLUTTER_ROOT': sdkRoot},
      );

      expect(results, hasLength(1));
      expect(results.single.status, FetchEngineStatus.copiedFromLocal);
      expect(results.single.revision, rev);
      expect(
        File(
          p.join(outRoot, rev, 'release', 'flutter_embedder.h'),
        ).readAsStringSync(),
        '// header',
      );
      expect(
        File(
          p.join(outRoot, rev, 'release', 'libflutter_engine.so'),
        ).readAsStringSync(),
        'so-bytes',
      );
    });

    test('downloads and extracts when local cache is missing', () async {
      const rev = '06a2e2a110089dff50fe635cffd2a61e1b24fbcd';
      final sdkRoot = writeFakeFlutterSdk(rev);
      final outRoot = p.join(tempDir.path, 'out');

      final seenUrls = <Uri>[];
      final results = await fetchEngine(
        options: FetchEngineOptions(
          modes: const <EngineMode>[EngineMode.profile],
          outputRoot: outRoot,
        ),
        environment: <String, String>{'FLUTTER_ROOT': sdkRoot},
        downloader: (url, dest) async {
          seenUrls.add(url);
          dest.writeAsStringSync('fake-zip');
          return true;
        },
        extractor: (archive, extractDir) async {
          File(
            p.join(extractDir.path, 'embedder.h'),
          ).writeAsStringSync('// extracted');
          File(
            p.join(extractDir.path, 'libflutter_engine.so'),
          ).writeAsStringSync('extracted-so');
        },
      );

      expect(seenUrls, hasLength(1));
      expect(results.single.status, FetchEngineStatus.downloaded);
      expect(
        File(
          p.join(outRoot, rev, 'profile', 'flutter_embedder.h'),
        ).readAsStringSync(),
        '// extracted',
      );
      expect(
        File(
          p.join(outRoot, rev, 'profile', 'libflutter_engine.so'),
        ).existsSync(),
        isTrue,
      );
    });

    test(
      'fails clearly with --no-download when artifacts are missing',
      () async {
        const rev = '06a2e2a110089dff50fe635cffd2a61e1b24fbcd';
        final sdkRoot = writeFakeFlutterSdk(rev);
        final outRoot = p.join(tempDir.path, 'out');

        await expectLater(
          () => fetchEngine(
            options: FetchEngineOptions(
              modes: const <EngineMode>[EngineMode.debug],
              outputRoot: outRoot,
              noDownload: true,
            ),
            environment: <String, String>{'FLUTTER_ROOT': sdkRoot},
          ),
          throwsA(isA<FetchEngineException>()),
        );
      },
    );

    test('dry-run does not create output directory', () async {
      const rev = '06a2e2a110089dff50fe635cffd2a61e1b24fbcd';
      final sdkRoot = writeFakeFlutterSdk(rev);
      final outRoot = p.join(tempDir.path, 'out');

      final results = await fetchEngine(
        options: FetchEngineOptions(
          modes: const <EngineMode>[EngineMode.release],
          outputRoot: outRoot,
          dryRun: true,
        ),
        environment: <String, String>{'FLUTTER_ROOT': sdkRoot},
      );

      expect(results.single.status, FetchEngineStatus.dryRun);
      expect(Directory(outRoot).existsSync(), isFalse);
    });
  });

  group('release engine', () {
    // Not a real revision: no local cache can stand in for the download.
    const revision = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    late Directory temp;
    late Map<String, String> environment;
    late FetchEngineOptions Function({bool pin}) options;
    var served = 'engine';

    setUp(() async {
      served = 'engine';
      temp = await Directory.systemTemp.createTemp('engine_pins_test_');
      final sdk = p.join(temp.path, 'sdk');
      File(p.join(sdk, 'bin', 'internal', 'engine.version'))
        ..createSync(recursive: true)
        ..writeAsStringSync('$revision\n');
      environment = {'FLUTTER_ROOT': sdk};
      options = ({bool pin = false}) => FetchEngineOptions(
        modes: const [EngineMode.release],
        outputRoot: p.join(temp.path, 'out'),
        pinsPath: p.join(temp.path, 'pins.json'),
        pin: pin,
        force: true,
      );
    });

    tearDown(() async => temp.delete(recursive: true));

    Future<List<FetchEngineModeResult>> fetch({bool pin = false}) =>
        fetchEngine(
          options: options(pin: pin),
          environment: environment,
          downloader: (url, dest) async {
            dest.writeAsStringSync(served);
            return true;
          },
          extractor: (_, dir) async => File(
            p.join(dir.path, 'libflutter_engine.so'),
          ).writeAsStringSync('so'),
        );

    test('refuses a revision that is not pinned', () async {
      await expectLater(
        fetch(),
        throwsA(
          isA<FetchEngineException>().having(
            (e) => e.message,
            'message',
            contains('--pin'),
          ),
        ),
      );
    });

    test('pins, then accepts the same files only', () async {
      await fetch(pin: true);
      expect(readEnginePins(options().pinsPath)[revision]!.keys, [
        kReleaseEngineArchive,
        kReleaseEngineHeader,
      ]);

      // The destination counts as a local cache: start from nothing.
      final out = Directory(p.join(temp.path, 'out'))
        ..deleteSync(recursive: true);
      final results = await fetch();
      expect(results.single.status, FetchEngineStatus.downloaded);
      expect(results.single.urls, releaseEngineUrls(revision));
      expect(
        File(
          p.join(results.single.destinationDir, 'flutter_embedder.h'),
        ).existsSync(),
        isTrue,
      );

      served = 'tampered';
      out.deleteSync(recursive: true);
      await expectLater(
        fetch(),
        throwsA(
          isA<FetchEngineException>().having(
            (e) => e.message,
            'message',
            contains('SHA-256 mismatch'),
          ),
        ),
      );
    });

    test('the local Flutter revision of the repository is pinned', () {
      expect(
        readEnginePins(kEnginePinsPath),
        contains('06a2e2a110089dff50fe635cffd2a61e1b24fbcd'),
      );
    });
  });
}
