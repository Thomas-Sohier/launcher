/// The pure part of `tool/release.dart`: which version the commits call for,
/// and the notes that go with it.
library;

/// What was asked on the command line.
enum ReleaseLevel { auto, patch, minor, major, beta }

/// A release was refused; [message] says why and what to do.
class ReleaseRefused implements Exception {
  const ReleaseRefused(this.message);

  final String message;

  @override
  String toString() => message;
}

/// `X.Y.Z` or `X.Y.Z-beta.N`.
class Version implements Comparable<Version> {
  const Version(this.major, this.minor, this.patch, [this.beta]);

  final int major;
  final int minor;
  final int patch;
  final int? beta;

  static final _pattern = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)(?:-beta\.(\d+))?$');

  static Version? tryParse(String text) {
    final match = _pattern.firstMatch(text.trim());
    if (match == null) return null;
    final beta = match.group(4);
    return Version(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
      beta == null ? null : int.parse(beta),
    );
  }

  Version get core => Version(major, minor, patch);

  Version withBeta(int number) => Version(major, minor, patch, number);

  @override
  int compareTo(Version other) {
    var result = major.compareTo(other.major);
    if (result == 0) result = minor.compareTo(other.minor);
    if (result == 0) result = patch.compareTo(other.patch);
    if (result != 0) return result;
    final a = beta;
    final b = other.beta;
    if (a == b) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    return a.compareTo(b);
  }

  @override
  String toString() =>
      '$major.$minor.$patch${beta == null ? '' : '-beta.$beta'}';
}

/// A commit, as far as a release cares.
class Commit {
  Commit(this.subject, [this.body = '']);

  final String subject;
  final String body;

  static final _header = RegExp(r'^(\w+)(?:\(([^)]*)\))?(!)?:\s*(.+)$');
  static final _footer = RegExp(r'^BREAKING[ -]CHANGE:', multiLine: true);

  late final _match = _header.firstMatch(subject);
  String? get type => _match?.group(1)?.toLowerCase();
  String? get scope => _match?.group(2);
  String get description => _match?.group(4) ?? subject;
  bool get breaking => _match?.group(3) != null || _footer.hasMatch(body);
}

/// The release to make, or why there is none.
sealed class Decision {
  const Decision(this.reason);

  final String reason;
}

final class NothingToRelease extends Decision {
  const NothingToRelease(super.reason);
}

final class Release extends Decision {
  const Release(this.version, super.reason);

  final Version version;
}

enum _Bump { none, patch, minor }

_Bump _bumpOf(Iterable<Commit> commits, Version base) {
  var bump = _Bump.none;
  for (final commit in commits) {
    if (commit.breaking || commit.type == 'feat') return _Bump.minor;
    if (const {'fix', 'perf', 'refactor'}.contains(commit.type)) {
      bump = _Bump.patch;
    }
  }
  return bump;
}

Version _apply(Version version, _Bump bump) => switch (bump) {
  _Bump.minor => Version(version.major, version.minor + 1, 0),
  _Bump.patch => Version(version.major, version.minor, version.patch + 1),
  _Bump.none => version.core,
};

/// [tags] are the released versions reachable from HEAD, [pubspec] the version
/// of the tree, [sinceStable] the commits since the last stable tag (all of
/// them without one) and [sinceLast] those since the last tag of any kind.
Decision decide({
  required ReleaseLevel level,
  required List<Version> tags,
  required Version pubspec,
  required List<Commit> sinceStable,
  required List<Commit> sinceLast,
  String? confirmMajor,
}) {
  if (confirmMajor != null && level != ReleaseLevel.major) {
    throw const ReleaseRefused('--confirm-major only goes with `major`.');
  }
  final sorted = [...tags]..sort();
  final last = sorted.isEmpty ? null : sorted.last;
  final stable = sorted.where((v) => v.beta == null).lastOrNull;
  final pendingBeta = last != null && last.beta != null ? last : null;
  final base = stable ?? pendingBeta?.core ?? pubspec.core;

  Version betaOf(Version core) {
    var number = 0;
    for (final tag in sorted) {
      final beta = tag.beta;
      if (tag.core.compareTo(core) != 0) continue;
      if (beta != null && beta > number) number = beta;
    }
    return core.withBeta(number + 1);
  }

  /// A release never goes below the beta that announced it.
  Version atLeastBeta(Version core) =>
      pendingBeta != null && pendingBeta.core.compareTo(core) > 0
      ? pendingBeta.core
      : core;

  if (level == ReleaseLevel.major) {
    final version = Version(base.major + 1, 0, 0);
    if (confirmMajor != '$version') {
      throw ReleaseRefused(
        'A major release needs an explicit decision of the user: '
        '--confirm-major=$version',
      );
    }
    return Release(version, 'major release confirmed');
  }

  final breaking = sinceStable.any((commit) => commit.breaking);
  void refuseBreakingAfter1() {
    if (breaking && base.major >= 1) {
      throw const ReleaseRefused(
        'There is a breaking change: a major release needs the decision of '
        'the user (`major --confirm-major=X.0.0`).',
      );
    }
  }

  switch (level) {
    case ReleaseLevel.patch:
    case ReleaseLevel.minor:
      final bump = level == ReleaseLevel.minor ? _Bump.minor : _Bump.patch;
      return Release(
        atLeastBeta(_apply(base, bump)),
        '${level.name} release requested',
      );
    case ReleaseLevel.auto:
    case ReleaseLevel.beta:
      final isBeta = level == ReleaseLevel.beta;
      if (last == null) {
        final version = isBeta ? betaOf(pubspec.core) : pubspec;
        return Release(version, 'first release: the version of pubspec.yaml');
      }
      refuseBreakingAfter1();
      if (_bumpOf(sinceLast, base) == _Bump.none) {
        return NothingToRelease(
          'Only documentation, tests or chores since v$last: nothing to '
          'release.${pendingBeta == null ? '' : ' To publish it as stable: '
                    '`patch` or `minor`.'}',
        );
      }
      final bump = _bumpOf(sinceStable, base);
      final core = atLeastBeta(_apply(base, bump));
      final why = breaking
          ? 'breaking change while in 0.x: minor'
          : bump == _Bump.minor
          ? 'new features since v$base'
          : 'fixes since v$base';
      return Release(isBeta ? betaOf(core) : core, why);
    case ReleaseLevel.major:
      throw StateError('handled above');
  }
}

/// Bullets per section: the launcher shows the notes in a dialog.
const _maxBullets = 12;

/// Plain text that is also valid Markdown.
String releaseNotes(List<Commit> commits) {
  final sections = <String, bool Function(Commit)>{
    'Changements incompatibles': (c) => c.breaking,
    'Nouveautés': (c) => !c.breaking && c.type == 'feat',
    'Corrections': (c) => !c.breaking && c.type == 'fix',
    'Améliorations': (c) =>
        !c.breaking && (c.type == 'perf' || c.type == 'refactor'),
  };
  final blocks = <String>[];
  for (final MapEntry(key: title, value: belongs) in sections.entries) {
    final found = commits.where(belongs).toList();
    if (found.isEmpty) continue;
    final hidden = found.length - _maxBullets;
    blocks.add(
      [
        '$title :',
        '',
        for (final commit in found.take(_maxBullets)) _bullet(commit),
        if (hidden > 0) '- … et $hidden autres changements',
      ].join('\n'),
    );
  }
  return blocks.isEmpty ? 'Maintenance.' : blocks.join('\n\n');
}

String _bullet(Commit commit) {
  final scope = commit.scope == null ? '' : '${commit.scope} : ';
  return '- $scope${commit.description}';
}

const _changelogTitle = '# Changelog';

/// [changelog] with the section of [version] on top.
String addToChangelog(
  String changelog, {
  required Version version,
  required String date,
  required String notes,
}) {
  final rest = changelog.startsWith(_changelogTitle)
      ? changelog.substring(_changelogTitle.length).trimLeft()
      : changelog.trimLeft();
  return '$_changelogTitle\n\n## $version — $date\n\n$notes\n'
      '${rest.isEmpty ? '' : '\n$rest'}';
}

/// The notes of [version] in [changelog], or null.
String? changelogSection(String changelog, Version version) {
  final lines = changelog.split('\n');
  final start = lines.indexWhere((line) => line.startsWith('## $version — '));
  if (start < 0) return null;
  final body = lines.skip(start + 1).takeWhile((l) => !l.startsWith('## '));
  return body.join('\n').trim();
}
