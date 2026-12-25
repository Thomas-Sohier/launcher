// The shell scripts repeat the lists of bundle_layout.dart.

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/update/models/bundle_layout.dart';

import 'support/fake_bundle.dart';

void main() {
  Iterable<String> files(List<BundleEntry> entries) => [
    for (final entry in entries)
      if (!entry.isDirectory) entry.path,
  ];

  test('install.sh checks every required entry', () {
    final list = RegExp(
      r'required_files=\(([^)]*)\)',
    ).firstMatch(repoFile('deploy/bundle/install.sh'))!.group(1)!;
    expect(
      list.trim().split(RegExp(r'\s+')).toSet(),
      files(kRequiredBundleEntries).toSet(),
    );
  });

  test('the supervisor rolls back to a complete version only', () {
    final function = RegExp(
      r'complete_version\(\) \{(.*?)\n\}',
      dotAll: true,
    ).firstMatch(repoFile('deploy/bundle/start-embedder.sh'))!.group(1)!;
    for (final entry in kRuntimeBundleEntries) {
      expect(function, contains(entry.path));
    }
  });
}
