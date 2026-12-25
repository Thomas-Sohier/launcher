// tool/release.dart against a throwaway repository, a local bare origin and a
// fake gh. The check and the build are faked; tar, install.sh and ssh-keygen
// are real.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../tool/release.dart';
import '../../tool/release/plan.dart';
import '../support/fake_bundle.dart';

class _Lab {
  _Lab(this.temp);

  final Directory temp;
  String get repo => p.join(temp.path, 'repo');
  String get origin => p.join(temp.path, 'origin.git');

  /// Every command of the pipeline, in order.
  final calls = <String>[];
  final logs = <String>[];

  /// tag -> {asset name: size}
  final releases = <String, Map<String, int>>{};
  final createArgs = <List<String>>[];
  bool failCheck = false;
  bool failPush = false;
  bool failCreate = false;
  bool authenticated = true;

  String git(List<String> args, [String? directory]) {
    final result = Process.runSync(
      'git',
      args,
      workingDirectory: directory ?? repo,
    );
    if (result.exitCode != 0) {
      throw StateError('git $args: ${result.stderr}');
    }
    return '${result.stdout}'.trim();
  }

  void write(String path, String content) => File(p.join(repo, path))
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  String read(String path) => File(p.join(repo, path)).readAsStringSync();

  void commit(String subject) {
    write('work.txt', '$subject\n');
    git(['add', '-A']);
    git(['commit', '-q', '-m', subject]);
  }

  static Future<_Lab> create() async {
    final lab = _Lab(await Directory.systemTemp.createTemp('release_test_'));
    await Directory(lab.repo).create();
    lab.git(['init', '-q', '--bare', '-b', 'main', lab.origin], lab.temp.path);
    lab.git(['init', '-q', '-b', 'main']);
    for (final (key, value) in [
      ('user.name', 'Test'),
      ('user.email', 'test@example.invalid'),
      ('commit.gpgsign', 'false'),
      ('tag.gpgsign', 'false'),
      ('core.hooksPath', '.git/hooks'),
    ]) {
      lab.git(['config', key, value]);
    }
    lab.git(['remote', 'add', 'origin', lab.origin]);
    lab.write('.gitignore', 'build/\n');
    lab.write('pubspec.yaml', 'name: x\nversion: 0.1.0\n');
    lab.write('lib/src/app/app_version.dart', "const kAppVersion = '0.1.0';\n");
    lab.commit('feat: start');
    lab.git(['push', '-q', 'origin', 'main']);
    return lab;
  }

  ProcessResult _result(int code, [String out = '', String err = '']) =>
      ProcessResult(0, code, out, err);

  Future<ProcessResult> run(
    List<String> argv, {
    String? workingDirectory,
    Map<String, String>? environment,
    List<int>? stdin,
    bool inherit = false,
  }) async {
    calls.add(argv.join(' '));
    if (argv case ['dart', 'run', final script, ...]) {
      if (script == 'tool/check.dart') return _result(failCheck ? 1 : 0);
      final version = RegExp(
        r'version: (\S+)',
      ).firstMatch(read('pubspec.yaml'))!.group(1)!;
      await writeFakeBundle(
        p.join(repo, 'build', 'embedder', 'release', 'bundle'),
        version: version,
      );
      return _result(0);
    }
    if (argv.first == 'gh') return _gh(argv.sublist(1));
    if (failPush && argv[1] == 'push') {
      return _result(1, '', 'network down');
    }
    return runProcess(
      argv,
      workingDirectory: workingDirectory,
      environment: environment,
      stdin: stdin,
    );
  }

  ProcessResult _gh(List<String> args) {
    switch (args) {
      case ['auth', 'status']:
        return _result(authenticated ? 0 : 1);
      case ['release', 'view', final tag, ...]:
        final assets = releases[tag];
        if (assets == null) return _result(1, '', 'release not found');
        return _result(
          0,
          jsonEncode({
            'tagName': tag,
            'assets': [
              for (final MapEntry(:key, :value) in assets.entries)
                {'name': key, 'size': value},
            ],
          }),
        );
      case ['release', 'create' || 'upload', final tag, ...final rest]:
        if (failCreate) return _result(1, '', 'HTTP 502');
        createArgs.add(args);
        final assets = releases.putIfAbsent(tag, () => {});
        for (final path in rest.takeWhile((a) => !a.startsWith('--'))) {
          assets[p.basename(path)] = File(path).lengthSync();
        }
        return _result(0);
    }
    return _result(1, '', 'unexpected gh $args');
  }

  Future<int> release(List<String> args, {String publicKey = ''}) => Releaser(
    root: repo,
    options: parseReleaseArgs(args),
    runner: run,
    publicKey: publicKey,
    environment: {'PATH': Platform.environment['PATH']!},
    now: () => DateTime(2026, 12, 25),
    log: logs.add,
  ).run();

  String get log => logs.join('\n');
  String get status => git(['status', '--porcelain']);
  String get head => git(['rev-parse', 'HEAD']);
  String get originHead => git(['rev-parse', 'main'], origin);
  List<String> get originTags =>
      git(['tag'], origin).split('\n').where((t) => t.isNotEmpty).toList();
}

void main() {
  group(
    'tool/release.dart',
    skip: Platform.isLinux ? false : 'needs a Unix shell',
    () {
      late _Lab lab;

      setUp(() async => lab = await _Lab.create());
      tearDown(() async => lab.temp.delete(recursive: true));

      int at(String prefix) =>
          lab.calls.indexWhere((call) => call.startsWith(prefix));

      void expectNothingDone(String head) {
        expect(lab.head, head);
        expect(lab.status, isEmpty);
        expect(lab.originTags, isEmpty);
        expect(lab.releases, isEmpty);
        expect(File(p.join(lab.repo, 'CHANGELOG.md')).existsSync(), isFalse);
      }

      test('releases in order: check, build, commit, push, publish', () async {
        lab.commit('fix: unpushed');

        expect(await lab.release([]), 0, reason: lab.log);

        final order = [
          at('git fetch'),
          at('dart run tool/check.dart --require-native'),
          at('dart run tool/build_embedder.dart --mode=release'),
          at('tar -czf'),
          at('bash '),
          at('git commit'),
          at('git tag -a v0.1.0'),
          at('git push --atomic origin HEAD:refs/heads/main'),
          at('gh release create v0.1.0'),
        ];
        expect(
          order,
          everyElement(isNonNegative),
          reason: lab.calls.join('\n'),
        );
        expect(order, [...order]..sort());
        expect(lab.originHead, lab.head);
        expect(lab.originTags, ['v0.1.0']);
        expect(lab.status, isEmpty);
        expect(lab.git(['log', '-1', '--format=%s']), 'chore(release): v0.1.0');
        expect(lab.read('CHANGELOG.md'), contains('## 0.1.0 — 2026-12-25'));
        expect(lab.releases['v0.1.0']!.keys, hasLength(2));
        expect(lab.createArgs.single, contains('--verify-tag'));
        expect(lab.createArgs.single, isNot(contains('--prerelease')));
        expect(lab.calls.join(), isNot(contains('--force')));
        expect(lab.log, contains('Unpushed commits'));
      });

      test('bumps the next one, and marks a beta', () async {
        expect(await lab.release([]), 0, reason: lab.log);
        lab.commit('docs: words');
        expect(await lab.release([]), 0);
        expect(lab.originTags, ['v0.1.0']);
        expect(lab.log, contains('nothing to release'));

        lab.commit('feat: more');
        expect(await lab.release(['beta']), 0, reason: lab.log);

        expect(lab.read('pubspec.yaml'), contains('version: 0.2.0-beta.1'));
        expect(
          lab.read('lib/src/app/app_version.dart'),
          contains("'0.2.0-beta.1'"),
        );
        expect(lab.createArgs.last, contains('--prerelease'));
      });

      test('a dry run leaves tree, git and GitHub alone', () async {
        final head = lab.head;

        expect(await lab.release(['--dry-run']), 0, reason: lab.log);

        expect(at('dart run tool/build_embedder.dart'), isNonNegative);
        expect(at('git commit'), -1);
        expect(at('git push'), -1);
        expect(at('gh release create'), -1);
        expectNothingDone(head);
      });

      test('preflight refusals', () async {
        Future<void> refused(String reason) async {
          lab.calls.clear();
          lab.logs.clear();
          expect(await lab.release([]), 1);
          expect(lab.log, contains(reason));
          expect(at('dart run'), -1);
        }

        lab.write('dirty.txt', 'x');
        await refused('not clean');
        File(p.join(lab.repo, 'dirty.txt')).deleteSync();

        lab.git(['switch', '-q', '-c', 'other']);
        await refused('from main');
        lab.git(['switch', '-q', 'main']);

        lab.authenticated = false;
        await refused('gh auth login');
        lab.authenticated = true;

        lab.releases['v0.1.0'] = {};
        await refused('already exists');
        lab.releases.clear();

        lab.commit('fix: remote');
        lab.git(['push', '-q', 'origin', 'main']);
        lab.git(['reset', '-q', '--hard', 'HEAD~1']);
        await refused('behind');
      });

      test('a failed check restores the written files', () async {
        final head = lab.head;
        lab.failCheck = true;

        expect(await lab.release(['patch']), 1);

        expect(lab.read('pubspec.yaml'), contains('version: 0.1.0\n'));
        expectNothingDone(head);
      });

      test('a failed push is resumed without bumping again', () async {
        lab.failPush = true;
        expect(await lab.release([]), 1);
        expect(lab.log, contains('--resume v0.1.0'));
        expect(lab.originTags, isEmpty);
        final release = lab.head;

        // A new run does not bump over a half-made release.
        lab.failPush = false;
        lab.logs.clear();
        lab.commit('feat: later');
        lab.git(['reset', '-q', '--hard', 'HEAD~1']);
        expect(await lab.release([]), 1);
        expect(lab.log, contains('--resume v0.1.0'));

        lab.calls.clear();
        expect(await lab.release(['--resume', 'v0.1.0']), 0, reason: lab.log);
        expect(lab.originHead, release);
        expect(lab.head, release);
        expect(lab.releases, contains('v0.1.0'));
        expect(at('dart run'), -1);
        expect(at('git commit'), -1);
        expect(at('git tag -a'), -1);
      });

      test('resume after the push checks the archive', () async {
        lab.failCreate = true;
        expect(await lab.release([]), 1);
        expect(lab.originTags, ['v0.1.0']);
        lab.failCreate = false;

        final archive = File(
          p.join(
            lab.repo,
            'build/release/v0.1.0/switch-launcher-linux-x86_64.tar.gz',
          ),
        );
        final bytes = archive.readAsBytesSync();
        archive.writeAsStringSync('other');
        expect(await lab.release(['--resume', 'v0.1.0']), 1);
        expect(lab.releases, isEmpty);

        archive.writeAsBytesSync(bytes);
        expect(await lab.release(['--resume', 'v0.1.0']), 0, reason: lab.log);
        expect(lab.releases['v0.1.0']!.keys, hasLength(2));
      });

      test('signs when the public key is set, and needs the key', () async {
        final key = p.join(lab.temp.path, 'key');
        Process.runSync('ssh-keygen', [
          '-q',
          '-t',
          'ed25519',
          '-N',
          '',
          '-f',
          key,
        ]);
        final publicKey = File('$key.pub').readAsStringSync().trim();
        final head = lab.head;

        expect(await lab.release([], publicKey: publicKey), 1);
        expect(lab.log, contains('expects signed releases'));
        expectNothingDone(head);

        expect(
          await lab.release(['--signing-key', key], publicKey: publicKey),
          0,
          reason: lab.log,
        );
        expect(lab.releases['v0.1.0']!.keys, hasLength(3));
        expect(lab.log, isNot(contains(key)));
      });
    },
  );

  test('arguments', () {
    expect(parseReleaseArgs([]).level, ReleaseLevel.auto);
    expect(
      parseReleaseArgs(['major', '--confirm-major=1.0.0']).confirmMajor,
      '1.0.0',
    );
    for (final args in [
      ['--bogus'],
      ['patch', 'minor'],
      ['--resume', 'v1.0.0', '--dry-run'],
      ['--repo', 'not a repo'],
    ]) {
      expect(() => parseReleaseArgs(args), throwsFormatException);
    }
  });
}
