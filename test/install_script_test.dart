// deploy/bundle/install.sh against a fake HOME.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/fake_bundle.dart';

void main() {
  group(
    'deploy/bundle/install.sh',
    skip: Platform.isLinux ? false : 'Linux-only shell script',
    () {
      late Directory temp;
      late String home;
      late String root;

      setUp(() async {
        temp = await Directory.systemTemp.createTemp('install_script_test_');
        home = p.join(temp.path, 'home');
        root = p.join(home, '.local', 'lib', 'switch-launcher-embedder');
        await Directory(home).create();
      });

      tearDown(() async => temp.delete(recursive: true));

      Future<String> bundle({String version = '0.2.0'}) async {
        final dir = p.join(temp.path, 'bundle-$version');
        await writeFakeBundle(dir, version: version);
        return dir;
      }

      Future<ProcessResult> install(
        String source, [
        List<String> args = const [],
      ]) => Process.run(
        'bash',
        [p.join(source, 'install.sh'), ...args],
        environment: {
          'HOME': home,
          'PATH': Platform.environment['PATH'] ?? '/usr/bin:/bin',
        },
        includeParentEnvironment: false,
      );

      Future<void> ok(String source, [List<String> args = const []]) async {
        final result = await install(source, args);
        expect(result.exitCode, 0, reason: '${result.stderr}${result.stdout}');
      }

      String link(String name) => Link(p.join(root, name)).targetSync();

      List<String> list(String dir) =>
          Directory(dir).listSync().map((e) => p.basename(e.path)).toList()
            ..sort();

      File inHome(String path) => File(p.join(home, path));

      /// The layout before `versions/`.
      Future<void> flat(String dir) async {
        for (final file in [
          'switch_launcher_embedder',
          'lib/libflutter_engine.so',
          'lib/libapp.so',
          'data/icudtl.dat',
          'data/flutter_assets/AssetManifest.bin',
        ]) {
          await writeExecutable(p.join(dir, file), 'flat $file');
        }
        await writeExecutable(p.join(dir, 'start-embedder.sh'), 'old');
      }

      test('fresh install', () async {
        await ok(await bundle());

        expect(link('current'), 'versions/0.2.0');
        expect(Link(p.join(root, 'previous')).existsSync(), isFalse);
        expect(list(p.join(root, 'versions')), ['0.2.0']);
        expect(
          File(p.join(root, 'start-embedder.sh')).readAsStringSync(),
          repoFile('deploy/bundle/start-embedder.sh'),
        );
        expect(Directory(p.join(home, '.config')).existsSync(), isFalse);
      });

      test('reinstalls never overwrite, and keep two versions', () async {
        await ok(await bundle(version: '0.1.0'));
        await ok(await bundle());
        expect(link('previous'), 'versions/0.1.0');
        for (final marker in ['update_pending', 'update_rolled_back']) {
          inHome('.local/state/switch-launcher/$marker')
            ..createSync(recursive: true)
            ..writeAsStringSync('0.2.0\n');
        }

        await ok(await bundle());

        expect(link('current'), startsWith('versions/0.2.0-'));
        expect(link('previous'), 'versions/0.2.0');
        expect(list(p.join(root, 'versions')), hasLength(2));
        expect(list(p.join(home, '.local/state/switch-launcher')), isEmpty);
      });

      test('migrates a flat install and keeps it as previous', () async {
        await flat(root);
        await writeExecutable(
          p.join(home, '.local', 'bin', 'switch-launcherd'),
          'old daemon',
        );
        await flat('$root.prev');

        await ok(await bundle());

        expect(list(root), [
          'current',
          'previous',
          'start-embedder.sh',
          'versions',
        ]);
        final previous = p.join(root, link('previous'));
        expect(p.basename(previous), startsWith('legacy-'));
        expect(
          File(p.join(previous, 'switch_launcher_embedder')).readAsStringSync(),
          startsWith('flat '),
        );
        expect(File(p.join(previous, 'run-session.sh')).existsSync(), isTrue);
        expect(
          File(p.join(previous, 'bin', 'switch-launcherd')).existsSync(),
          isTrue,
        );
        expect(inHome('.local/bin/switch-launcherd').existsSync(), isFalse);
        expect(Directory('$root.prev').existsSync(), isFalse);
      });

      test('run from the flat folder an old updater filled', () async {
        await writeFakeBundle(root);
        await flat('$root.prev');

        await ok(root, ['--session', 'bazzite']);

        expect(link('current'), 'versions/0.2.0');
        expect(link('previous'), startsWith('versions/legacy-'));
        expect(
          inHome(
            '.config/gamescope-session-plus/sessions.d/ogui-steam',
          ).existsSync(),
          isTrue,
        );
      });

      test('refuses a folder that holds something else', () async {
        inHome('.local/lib/switch-launcher-embedder/notes.txt')
          ..createSync(recursive: true)
          ..writeAsStringSync('mine');

        final result = await install(await bundle());

        expect(result.exitCode, isNot(0));
        expect('${result.stderr}', contains('not a launcher installation'));
        expect(list(root), ['notes.txt']);
      });

      test('refuses an incomplete bundle', () async {
        final source = await bundle();
        await File(p.join(source, 'lib', 'libapp.so')).delete();

        final result = await install(source);

        expect(result.exitCode, isNot(0));
        expect(Directory(root).existsSync(), isFalse);
      });

      test('bazzite session', () async {
        await ok(await bundle(), ['--session', 'bazzite']);

        expect(
          inHome(
            '.config/gamescope-session-plus/sessions.d/ogui-steam',
          ).existsSync(),
          isTrue,
        );
        expect(
          inHome('Desktop/switch-launcher.desktop').statSync().mode & 0x49,
          isNonZero,
        );
      });

      test('sway session keeps an existing config.toml', () async {
        final config = inHome('.config/switch-launcher/config.toml')
          ..createSync(recursive: true)
          ..writeAsStringSync('mine');

        await ok(await bundle(), ['--session', 'sway']);

        expect(config.readAsStringSync(), 'mine');
        expect(inHome('.config/sway/config').existsSync(), isTrue);
        expect(
          inHome(
            '.config/systemd/user/switch-launcher.service',
          ).readAsStringSync(),
          contains('SWITCH_LAUNCHER_BACKEND=wayland'),
        );
      });
    },
  );
}
