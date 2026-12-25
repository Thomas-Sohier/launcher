// A bundle as `tool/build_embedder.dart` lays it out, with the repository's
// real scripts and fake binaries, for the shell tests.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/update/models/bundle_layout.dart';

Future<void> writeExecutable(String path, String contents) async {
  final file = File(path);
  await file.parent.create(recursive: true);
  await file.writeAsString(contents);
  final chmod = await Process.run('chmod', ['+x', path]);
  if (chmod.exitCode != 0) throw StateError('chmod: ${chmod.stderr}');
}

String repoFile(String path) =>
    File(p.join(Directory.current.path, path)).readAsStringSync();

/// [embedder] is the body of the fake launcher.
Future<void> writeFakeBundle(
  String dir, {
  String version = '0.2.0',
  String embedder = 'exit 0',
}) async {
  const sources = {
    'install.sh': 'deploy/bundle/install.sh',
    'run-session.sh': 'deploy/bundle/run-session.sh',
    'share/start-embedder.sh': 'deploy/bundle/start-embedder.sh',
    'share/ogui-steam': 'deploy/bazzite/ogui-steam',
    'share/switch-launcher.desktop': 'deploy/bazzite/switch-launcher.desktop',
    'share/switch-launcher.service': 'deploy/systemd/switch-launcher.service',
    'share/sway/config': 'deploy/sway/config',
    'share/config.example.toml': 'config/config.example.toml',
  };
  for (final entry in kRequiredBundleEntries) {
    final path = p.join(dir, entry.path);
    if (entry.isDirectory) {
      await Directory(path).create(recursive: true);
      continue;
    }
    final source = sources[entry.path];
    await writeExecutable(path, switch (entry.path) {
      kEmbedderBinary => '#!/usr/bin/env bash\n$embedder\n',
      'VERSION' => '$version\n',
      _ => source == null ? '${entry.path}\n' : repoFile(source),
    });
  }
}
