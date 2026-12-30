/// Change-impact graph for incremental `tool/check.dart` runs.
///
/// Pure Dart library (no Flutter dependency) that maps a set of repo-relative
/// POSIX paths to the workspace packages, native C++ projects, and application
/// tests affected by those changes.
library;

import 'dart:collection';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Files whose modification invalidates all workspace packages and analysis.
const Set<String> _globalPackageInvalidators = <String>{
  'pubspec.yaml',
  'pubspec.lock',
  'analysis_options.yaml',
};

/// Files whose modification invalidates all application tests.
const Set<String> _globalAppTestInvalidators = <String>{
  'pubspec.yaml',
  'pubspec.lock',
  'analysis_options.yaml',
  'test/flutter_test_config.dart',
  'tool/check.dart',
};

/// Fast repository-wide guard tests always included when any `.dart` file
/// changes.
const List<String> _alwaysIncludedGuardTests = <String>[
  'test/theme_debt_test.dart',
  'test/motion_debt_test.dart',
  'test/layer_deps_test.dart',
];

/// All native C++ projects under `native/`.
const List<String> _allNativeProjects = <String>['daemon', 'embedder'];

/// Parsed workspace package graph rooted at a repository directory.
final class WorkspaceGraph {
  const WorkspaceGraph({
    required this.rootPackageName,
    required this.packageDirs,
    required this.dependencies,
    required this.reverseDependencies,
  });

  /// Root application package name from the root `pubspec.yaml`.
  final String rootPackageName;

  /// Map of workspace package name -> repo-relative POSIX directory
  /// (e.g. `launcher_network` -> `packages/launcher_network`).
  final Map<String, String> packageDirs;

  /// Direct intra-workspace dependencies for each workspace package.
  final Map<String, Set<String>> dependencies;

  /// Direct intra-workspace dependents (reverse edges) for each package.
  final Map<String, Set<String>> reverseDependencies;

  /// All workspace package names, sorted alphabetically.
  List<String> get packages {
    final names = packageDirs.keys.toList()..sort();
    return List<String>.unmodifiable(names);
  }

  /// Returns [seedPackages] expanded transitively through [reverseDependencies].
  Set<String> transitiveDependents(Iterable<String> seedPackages) {
    final visited = <String>{};
    final queue = Queue<String>();
    for (final pkg in seedPackages) {
      if (packageDirs.containsKey(pkg) && visited.add(pkg)) {
        queue.add(pkg);
      }
    }
    while (queue.isNotEmpty) {
      final current = queue.removeFirst();
      final dependents = reverseDependencies[current];
      if (dependents == null) continue;
      for (final dependent in dependents) {
        if (visited.add(dependent)) {
          queue.add(dependent);
        }
      }
    }
    return visited;
  }
}

/// Result of mapping changed repository files to the checks that must run.
final class ChangeSelection {
  const ChangeSelection({
    required this.fullRun,
    required this.packages,
    required this.nativeProjects,
    required this.appTests,
    required this.runFormat,
    required this.runAnalyze,
  });

  /// Whether a full check was forced (e.g. git unavailable or global change).
  final bool fullRun;

  /// Sorted list of affected workspace package names.
  final List<String> packages;

  /// Sorted list of affected native project names (`daemon`, `embedder`).
  final List<String> nativeProjects;

  /// Sorted list of affected repo-relative POSIX app test paths.
  final List<String> appTests;

  /// Whether `dart format` should run.
  final bool runFormat;

  /// Whether `flutter analyze` should run.
  final bool runAnalyze;
}

/// Loads the workspace package graph from `<root>/pubspec.yaml` and each
/// workspace member's `pubspec.yaml`.
WorkspaceGraph loadWorkspaceGraph(String root) {
  final rootPubspecFile = File(p.join(root, 'pubspec.yaml'));
  if (!rootPubspecFile.existsSync()) {
    return const WorkspaceGraph(
      rootPackageName: 'switch_launcher',
      packageDirs: <String, String>{},
      dependencies: <String, Set<String>>{},
      reverseDependencies: <String, Set<String>>{},
    );
  }

  final rootSource = rootPubspecFile.readAsStringSync();
  final rootParsed = _parsePubspec(rootSource);
  final rootPackageName = rootParsed.name ?? 'switch_launcher';

  final packageDirs = <String, String>{};
  final rawDeps = <String, Set<String>>{};

  for (final rawEntry in rootParsed.workspace) {
    final relDir = _normalizePosix(rawEntry);
    if (relDir.isEmpty) continue;
    final pkgPubspecFile = File(p.join(root, relDir, 'pubspec.yaml'));
    if (!pkgPubspecFile.existsSync()) continue;
    final pkgParsed = _parsePubspec(pkgPubspecFile.readAsStringSync());
    final pkgName = pkgParsed.name ?? p.posix.basename(relDir);
    packageDirs[pkgName] = relDir;
    rawDeps[pkgName] = <String>{
      ...pkgParsed.dependencies,
      ...pkgParsed.devDependencies,
    };
  }

  final knownPackages = packageDirs.keys.toSet();
  final dependencies = <String, Set<String>>{
    for (final pkg in knownPackages) pkg: <String>{},
  };
  final reverseDependencies = <String, Set<String>>{
    for (final pkg in knownPackages) pkg: <String>{},
  };

  for (final entry in rawDeps.entries) {
    final pkg = entry.key;
    for (final dep in entry.value) {
      if (dep != pkg && knownPackages.contains(dep)) {
        dependencies[pkg]!.add(dep);
        reverseDependencies[dep]!.add(pkg);
      }
    }
  }

  return WorkspaceGraph(
    rootPackageName: rootPackageName,
    packageDirs: Map<String, String>.unmodifiable(packageDirs),
    dependencies: Map<String, Set<String>>.unmodifiable(<String, Set<String>>{
      for (final entry in dependencies.entries)
        entry.key: Set<String>.unmodifiable(entry.value),
    }),
    reverseDependencies:
        Map<String, Set<String>>.unmodifiable(<String, Set<String>>{
          for (final entry in reverseDependencies.entries)
            entry.key: Set<String>.unmodifiable(entry.value),
        }),
  );
}

/// Computes the sorted list of workspace package names affected by
/// [changedFiles].
List<String> affectedPackages({
  required WorkspaceGraph graph,
  required Iterable<String> changedFiles,
}) {
  final normalized = changedFiles.map(_normalizePosix).toSet();
  if (normalized.any(_globalPackageInvalidators.contains)) {
    return graph.packages;
  }

  final direct = <String>{};
  for (final file in normalized) {
    for (final entry in graph.packageDirs.entries) {
      final dir = entry.value;
      if (file == dir || file.startsWith('$dir/')) {
        direct.add(entry.key);
      }
    }
  }

  final expanded = graph.transitiveDependents(direct).toList()..sort();
  return List<String>.unmodifiable(expanded);
}

/// Computes the sorted list of native C++ projects affected by [changedFiles].
List<String> affectedNative(Iterable<String> changedFiles) {
  final normalized = changedFiles.map(_normalizePosix).toSet();
  final result = <String>[];
  for (final project in _allNativeProjects) {
    final prefix = 'native/$project/';
    if (normalized.any(
      (file) => file == 'tool/check.dart' || file.startsWith(prefix),
    )) {
      result.add(project);
    }
  }
  result.sort();
  return List<String>.unmodifiable(result);
}

/// Computes the sorted subset of [allAppTests] affected by [changedFiles].
List<String> affectedAppTests({
  required String root,
  required WorkspaceGraph graph,
  required Iterable<String> changedFiles,
  required Iterable<String> allAppTests,
}) {
  final normalizedTests = allAppTests.map(_normalizePosix).toSet().toList()
    ..sort();
  final normalizedChanged = changedFiles.map(_normalizePosix).toSet();

  if (normalizedChanged.isEmpty) {
    return const <String>[];
  }

  if (normalizedChanged.any(
    (file) =>
        _globalAppTestInvalidators.contains(file) ||
        file.startsWith('assets/') ||
        file.startsWith('config/'),
  )) {
    return List<String>.unmodifiable(normalizedTests);
  }

  // Build reverse directive graph (target -> files that import/export/part it)
  // across lib/, test/, and tool/.
  final importers = <String, Set<String>>{};
  for (final scanDir in const <String>['lib', 'test', 'tool']) {
    final dir = Directory(p.join(root, scanDir));
    if (!dir.existsSync()) continue;
    for (final entity in dir.listSync(recursive: true, followLinks: false)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final relPath = _normalizePosix(p.relative(entity.path, from: root));
      final source = entity.readAsStringSync();
      for (final directive in _parseDartDirectives(source)) {
        final target = _resolveDartUri(relPath, directive.uri, graph);
        if (target == null) continue;
        importers.putIfAbsent(target, () => <String>{}).add(relPath);
        // `part` / `part of` couple library and part file in both directions.
        if (directive.isPart) {
          importers.putIfAbsent(relPath, () => <String>{}).add(target);
        }
      }
    }
  }

  // Seed dirty nodes.
  final dirty = <String>{};
  final queue = Queue<String>();
  void markDirty(String path) {
    if (dirty.add(path)) {
      queue.add(path);
    }
  }

  for (final file in normalizedChanged) {
    if (!file.endsWith('.dart')) continue;
    if (file.startsWith('lib/') ||
        file.startsWith('test/') ||
        file.startsWith('tool/')) {
      markDirty(file);
    }
  }

  // Any affected workspace package invalidates all of its `lib/**/*.dart`
  // files (plus any changed/deleted `.dart` files under its `lib/`).
  final affectedPkgs = affectedPackages(
    graph: graph,
    changedFiles: normalizedChanged,
  );
  for (final pkg in affectedPkgs) {
    final pkgDir = graph.packageDirs[pkg];
    if (pkgDir == null) continue;
    final libPrefix = '$pkgDir/lib/';
    for (final file in normalizedChanged) {
      if (file.startsWith(libPrefix) && file.endsWith('.dart')) {
        markDirty(file);
      }
    }
    final pkgLibDir = Directory(p.join(root, pkgDir, 'lib'));
    if (!pkgLibDir.existsSync()) continue;
    for (final entity in pkgLibDir.listSync(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final relPath = _normalizePosix(p.relative(entity.path, from: root));
      markDirty(relPath);
    }
  }

  // Propagate backward through importers.
  while (queue.isNotEmpty) {
    final current = queue.removeFirst();
    final dependents = importers[current];
    if (dependents == null) continue;
    for (final dep in dependents) {
      markDirty(dep);
    }
  }

  final anyDartChanged = normalizedChanged.any((f) => f.endsWith('.dart'));
  final selected = <String>{
    for (final testPath in normalizedTests)
      if (dirty.contains(testPath)) testPath,
  };

  if (anyDartChanged) {
    final availableTests = normalizedTests.toSet();
    for (final guard in _alwaysIncludedGuardTests) {
      if (availableTests.contains(guard)) {
        selected.add(guard);
      }
    }
  }

  final sorted = selected.toList()..sort();
  return List<String>.unmodifiable(sorted);
}

/// Computes the full [ChangeSelection] for a check run.
///
/// When [changedFiles] is `null` (for example, git failed or the base ref does
/// not exist), returns a full run selecting every package, native project, and
/// test.
ChangeSelection selectChanges({
  required String root,
  required WorkspaceGraph graph,
  required Set<String>? changedFiles,
  required List<String> allAppTests,
}) {
  final sortedTests = allAppTests.map(_normalizePosix).toSet().toList()..sort();

  if (changedFiles == null) {
    return ChangeSelection(
      fullRun: true,
      packages: graph.packages,
      nativeProjects: _allNativeProjects,
      appTests: List<String>.unmodifiable(sortedTests),
      runFormat: true,
      runAnalyze: true,
    );
  }

  final normalized = changedFiles.map(_normalizePosix).toSet();
  final hasDartChange = normalized.any((file) => file.endsWith('.dart'));
  final hasGlobalConfig = normalized.any(
    (file) =>
        _globalPackageInvalidators.contains(file) ||
        file.endsWith('/pubspec.yaml') ||
        file == 'tool/check.dart',
  );

  final packages = affectedPackages(graph: graph, changedFiles: normalized);
  final nativeProjects = affectedNative(normalized);
  final appTests = affectedAppTests(
    root: root,
    graph: graph,
    changedFiles: normalized,
    allAppTests: sortedTests,
  );

  return ChangeSelection(
    fullRun: normalized.contains('tool/check.dart'),
    packages: packages,
    nativeProjects: nativeProjects,
    appTests: appTests,
    runFormat: hasDartChange,
    runAnalyze: hasDartChange || hasGlobalConfig,
  );
}

/// Collects changed repo-relative POSIX paths from git:
/// - committed changes since [base] (`git diff --name-only <base>...HEAD`)
/// - unstaged changes (`git diff --name-only`)
/// - staged changes (`git diff --name-only --cached`)
/// - untracked files (`git ls-files --others --exclude-standard`)
///
/// Returns `null` if git is unavailable, [root] is not a git repository, or
/// [base] does not exist, signalling the caller to fall back to a full check.
Future<Set<String>?> changedFilesFromGit(
  String root, {
  String base = 'origin/main',
}) async {
  Future<ProcessResult?> runGit(List<String> args) async {
    try {
      return await Process.run('git', args, workingDirectory: root);
    } on ProcessException {
      return null;
    }
  }

  final verify = await runGit(<String>[
    'rev-parse',
    '--verify',
    '--quiet',
    base,
  ]);
  if (verify == null || verify.exitCode != 0) {
    return null;
  }

  final commands = <List<String>>[
    <String>['diff', '--name-only', '$base...HEAD'],
    <String>['diff', '--name-only'],
    <String>['diff', '--name-only', '--cached'],
    <String>['ls-files', '--others', '--exclude-standard'],
  ];

  final files = <String>{};
  for (final args in commands) {
    final result = await runGit(args);
    if (result == null || result.exitCode != 0) {
      return null;
    }
    final stdoutText = '${result.stdout}';
    for (final rawLine in stdoutText.split('\n')) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) continue;
      files.add(_normalizePosix(trimmed));
    }
  }

  return files;
}

String _normalizePosix(String path) {
  final replaced = path.replaceAll('\\', '/').trim();
  if (replaced.isEmpty) return '';
  final normalized = p.posix.normalize(replaced);
  if (normalized == '.') return '';
  if (normalized.startsWith('./')) {
    return normalized.substring(2);
  }
  return normalized;
}

final class _ParsedPubspec {
  const _ParsedPubspec({
    required this.name,
    required this.workspace,
    required this.dependencies,
    required this.devDependencies,
  });

  final String? name;
  final List<String> workspace;
  final Set<String> dependencies;
  final Set<String> devDependencies;
}

_ParsedPubspec _parsePubspec(String source) {
  String? name;
  final workspace = <String>[];
  final dependencies = <String>{};
  final devDependencies = <String>{};

  String? currentSection;
  int? sectionChildIndent;

  for (final rawLine in source.split('\n')) {
    final line = _stripYamlComment(rawLine);
    if (line.trim().isEmpty) continue;

    final indent = _leadingSpaces(line);
    final trimmed = line.trim();

    if (indent == 0) {
      currentSection = null;
      sectionChildIndent = null;
      final colonIndex = trimmed.indexOf(':');
      if (colonIndex <= 0) continue;
      final key = trimmed.substring(0, colonIndex).trim();
      final rest = trimmed.substring(colonIndex + 1).trim();
      if (key == 'name' && rest.isNotEmpty) {
        name = _unquote(rest);
      } else if (key == 'workspace' ||
          key == 'dependencies' ||
          key == 'dev_dependencies') {
        currentSection = key;
      }
      continue;
    }

    if (currentSection == null) continue;

    if (currentSection == 'workspace') {
      if (trimmed.startsWith('-')) {
        final item = _unquote(trimmed.substring(1).trim());
        if (item.isNotEmpty) {
          workspace.add(item);
        }
      }
      continue;
    }

    // dependencies / dev_dependencies: capture only immediate child keys.
    sectionChildIndent ??= indent;
    if (indent != sectionChildIndent) continue;
    final colonIndex = trimmed.indexOf(':');
    if (colonIndex <= 0) continue;
    final depName = _unquote(trimmed.substring(0, colonIndex).trim());
    if (depName.isEmpty) continue;
    if (currentSection == 'dependencies') {
      dependencies.add(depName);
    } else if (currentSection == 'dev_dependencies') {
      devDependencies.add(depName);
    }
  }

  return _ParsedPubspec(
    name: name,
    workspace: workspace,
    dependencies: dependencies,
    devDependencies: devDependencies,
  );
}

String _stripYamlComment(String line) {
  var inSingle = false;
  var inDouble = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (ch == "'" && !inDouble) {
      inSingle = !inSingle;
    } else if (ch == '"' && !inSingle) {
      inDouble = !inDouble;
    } else if (ch == '#' && !inSingle && !inDouble) {
      if (i == 0 || line[i - 1] == ' ' || line[i - 1] == '\t') {
        return line.substring(0, i);
      }
    }
  }
  return line;
}

int _leadingSpaces(String line) {
  var count = 0;
  while (count < line.length && line[count] == ' ') {
    count++;
  }
  return count;
}

String _unquote(String value) {
  if (value.length >= 2) {
    final first = value[0];
    final last = value[value.length - 1];
    if ((first == '"' && last == '"') || (first == "'" && last == "'")) {
      return value.substring(1, value.length - 1);
    }
  }
  return value;
}

final class _DartDirective {
  const _DartDirective({required this.uri, required this.isPart});

  final String uri;
  final bool isPart;
}

final RegExp _directivePattern = RegExp(
  r'''(?:^|[;\s])(import|export|part\s+of|part)\s+['"]([^'"]+)['"]''',
);

List<_DartDirective> _parseDartDirectives(String source) {
  final stripped = _stripDartComments(source);
  final directives = <_DartDirective>[];
  for (final match in _directivePattern.allMatches(stripped)) {
    final keyword = match.group(1)!;
    final uri = match.group(2)!;
    directives.add(
      _DartDirective(uri: uri, isPart: keyword.startsWith('part')),
    );
  }
  return directives;
}

String _stripDartComments(String source) {
  final buffer = StringBuffer();
  var i = 0;
  var inSingle = false;
  var inDouble = false;

  while (i < source.length) {
    final ch = source[i];
    final next = i + 1 < source.length ? source[i + 1] : '';

    if (!inSingle && !inDouble && ch == '/' && next == '/') {
      while (i < source.length && source[i] != '\n') {
        i++;
      }
      continue;
    }

    if (!inSingle && !inDouble && ch == '/' && next == '*') {
      i += 2;
      while (i + 1 < source.length &&
          !(source[i] == '*' && source[i + 1] == '/')) {
        if (source[i] == '\n') buffer.write('\n');
        i++;
      }
      i += 2;
      continue;
    }

    if (ch == '\\' && (inSingle || inDouble) && i + 1 < source.length) {
      buffer
        ..write(ch)
        ..write(next);
      i += 2;
      continue;
    }

    if (ch == "'" && !inDouble) {
      inSingle = !inSingle;
    } else if (ch == '"' && !inSingle) {
      inDouble = !inDouble;
    }

    buffer.write(ch);
    i++;
  }

  return buffer.toString();
}

String? _resolveDartUri(String fromFile, String uri, WorkspaceGraph graph) {
  if (uri.startsWith('dart:')) return null;

  if (uri.startsWith('package:')) {
    final rest = uri.substring('package:'.length);
    final slash = rest.indexOf('/');
    if (slash <= 0) return null;
    final pkgName = rest.substring(0, slash);
    final rel = rest.substring(slash + 1);
    if (pkgName == graph.rootPackageName) {
      return _normalizePosix('lib/$rel');
    }
    final pkgDir = graph.packageDirs[pkgName];
    if (pkgDir != null) {
      return _normalizePosix('$pkgDir/lib/$rel');
    }
    return null;
  }

  final dir = p.posix.dirname(fromFile);
  return _normalizePosix(p.posix.join(dir, uri));
}
