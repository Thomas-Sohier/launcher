import 'package:flutter_test/flutter_test.dart';

import '../../tool/release/plan.dart';

void main() {
  Version v(String text) => Version.tryParse(text)!;

  Decision plan(
    List<String> subjects, {
    ReleaseLevel level = ReleaseLevel.auto,
    List<String> tags = const ['v0.3.1'],
    String pubspec = '0.3.1',
    List<String>? sinceLast,
    String? confirmMajor,
  }) => decide(
    level: level,
    tags: [for (final tag in tags) v(tag)],
    pubspec: v(pubspec),
    sinceStable: [for (final s in subjects) Commit(s)],
    sinceLast: [for (final s in sinceLast ?? subjects) Commit(s)],
    confirmMajor: confirmMajor,
  );

  String version(Decision decision) => '${(decision as Release).version}';

  Matcher refused(String text) => throwsA(
    isA<ReleaseRefused>().having((e) => e.message, 'message', contains(text)),
  );

  test('auto reads the conventional commits', () {
    expect(version(plan(['fix: a', 'feat(ui): b'])), '0.4.0');
    for (final type in ['fix', 'perf', 'refactor']) {
      expect(version(plan(['$type: a'])), '0.3.2');
    }
    expect(
      plan(['docs: a', 'test: b', 'chore: c', 'style: d', 'ci: e', 'wip']),
      isA<NothingToRelease>(),
    );
  });

  test('a breaking change is a minor in 0.x, a decision from 1.0.0', () {
    expect(version(plan(['fix!: a'])), '0.4.0');
    expect(Commit('fix: a', 'text\n\nBREAKING CHANGE: b').breaking, isTrue);
    for (final level in [ReleaseLevel.auto, ReleaseLevel.beta]) {
      expect(
        () => plan(['feat!: a'], level: level, tags: ['v1.2.0']),
        refused('decision'),
      );
    }
  });

  test('a major needs the exact confirmation', () {
    expect(
      () => plan(['feat: a'], level: ReleaseLevel.major),
      refused('--confirm-major=1.0.0'),
    );
    expect(
      () => plan(['feat: a'], level: ReleaseLevel.major, confirmMajor: '2.0.0'),
      refused('--confirm-major=1.0.0'),
    );
    expect(
      version(
        plan(['feat: a'], level: ReleaseLevel.major, confirmMajor: '1.0.0'),
      ),
      '1.0.0',
    );
    expect(
      () => plan(['feat: a'], confirmMajor: '1.0.0'),
      refused('only goes with'),
    );
  });

  test('patch and minor force the level', () {
    expect(version(plan(['feat: a'], level: ReleaseLevel.patch)), '0.3.2');
    expect(version(plan(['docs: a'], level: ReleaseLevel.minor)), '0.4.0');
  });

  test('betas count up, and the stable release drops the suffix', () {
    expect(
      version(plan(['feat: a'], level: ReleaseLevel.beta)),
      '0.4.0-beta.1',
    );
    expect(
      version(
        plan(
          ['feat: a', 'fix: b'],
          level: ReleaseLevel.beta,
          tags: ['v0.3.1', 'v0.4.0-beta.1'],
          sinceLast: ['fix: b'],
        ),
      ),
      '0.4.0-beta.2',
    );
    expect(
      version(
        plan(
          ['feat: a', 'fix: b'],
          tags: ['v0.3.1', 'v0.4.0-beta.2'],
          sinceLast: ['fix: b'],
        ),
      ),
      '0.4.0',
    );
    final nothingNew = plan(
      ['feat: a'],
      tags: ['v0.3.1', 'v0.4.0-beta.1'],
      sinceLast: [],
    );
    expect(nothingNew, isA<NothingToRelease>());
    expect(
      version(
        plan(
          ['fix: a'],
          level: ReleaseLevel.patch,
          tags: ['v0.3.1', 'v0.4.0-beta.1'],
        ),
      ),
      '0.4.0',
    );
  });

  test('without a tag, auto releases the version of the tree', () {
    Decision first(ReleaseLevel level) =>
        plan(['feat: a'], level: level, tags: [], pubspec: '0.1.0');
    expect(version(first(ReleaseLevel.auto)), '0.1.0');
    expect(version(first(ReleaseLevel.patch)), '0.1.1');
    expect(version(first(ReleaseLevel.beta)), '0.1.0-beta.1');
  });

  test('versions compare like semver', () {
    final sorted = [
      v('0.10.0'),
      v('0.4.0'),
      v('0.4.0-beta.10'),
      v('0.4.0-beta.2'),
    ]..sort();
    expect(sorted.join(' '), '0.4.0-beta.2 0.4.0-beta.10 0.4.0 0.10.0');
  });

  test('notes group the commits and stay short', () {
    final notes = releaseNotes([
      Commit('feat(réseau): Wi-Fi'),
      for (var i = 0; i < 15; i++) Commit('fix: bug $i'),
      Commit('docs: hidden'),
    ]);
    expect(notes, startsWith('Nouveautés :\n\n- réseau : Wi-Fi\n\n'));
    expect(notes, contains('… et 3 autres changements'));
    expect(notes, isNot(contains('hidden')));
  });

  test('the changelog keeps the newest section on top', () {
    final first = addToChangelog(
      '',
      version: v('0.1.0'),
      date: '2026-01-01',
      notes: 'one',
    );
    final second = addToChangelog(
      first,
      version: v('0.2.0'),
      date: '2026-02-01',
      notes: 'two',
    );
    expect(second, startsWith('# Changelog\n\n## 0.2.0 — 2026-02-01\n\ntwo\n'));
    expect(changelogSection(second, v('0.1.0')), 'one');
    expect(changelogSection(second, v('0.2.0')), 'two');
    expect(changelogSection(second, v('0.3.0')), isNull);
  });
}
