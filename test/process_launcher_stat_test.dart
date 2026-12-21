import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/lifecycle/process_launcher.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('fakeproc'));
  tearDown(() => root.deleteSync(recursive: true));

  void stat(int pid, String content) {
    Directory('${root.path}/$pid').createSync();
    File('${root.path}/$pid/stat').writeAsStringSync(content);
  }

  // pid (comm) state ppid pgrp ... starttime (index 19 after state)
  String line(String comm, int pgrp) =>
      '1 ($comm) S 1 $pgrp 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 777 0';

  test('stat valide, nom avec parenthèses, tronqué ou sans )', () {
    stat(10, line('foo', 42));
    stat(11, line('(foo) (bar)', 42));
    stat(12, '12 (x) S 1');
    stat(13, 'garbage');
    final l = ProcessLauncher(procRoot: root.path);
    expect(l.pidInGroup(10, 42), isTrue);
    expect(l.pidInGroup(11, 42), isTrue);
    expect(l.pidInGroup(12, 42), isFalse);
    expect(l.pidInGroup(13, 42), isFalse);
    expect(l.groupPids(42), {10, 11});
  });

  test(
    'a launched process is followed in its own group, not the launcher\'s',
    () async {
      final l = ProcessLauncher();
      final res = await l.launch(
        const MenuEntry(id: 's', title: 'S', exec: 'sleep', args: ['5']),
      );
      addTearDown(() => Process.killPid(res.pid));
      expect(res.pgid, res.pid);
      expect(l.groupPids(res.pgid), {res.pid});
      expect(l.pidInGroup(pid, res.pgid), isFalse);
    },
    skip: Platform.isLinux ? false : 'setsid is Linux-only',
  );
}
