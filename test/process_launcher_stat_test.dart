import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/linux/linux_process.dart';
import 'package:switch_launcher/src/lifecycle/linux/proc_fs.dart';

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
    final proc = ProcFs(root: root.path);
    expect(proc.stat(10), (parent: 1, pgid: 42, startTime: 777));
    expect(proc.stat(11)?.pgid, 42);
    expect(proc.stat(12), isNull);
    expect(proc.stat(13), isNull);
    expect(proc.stat(99), isNull);
    expect(proc.groupMembers(42), {10, 11});
  });

  test('members of a tree, and one process looked up without a scan', () {
    String child(int parent) =>
        line('x', 42).replaceFirst('S 1 ', 'S $parent ');
    stat(20, child(1));
    stat(21, child(20));
    stat(22, child(21));
    stat(30, child(1));
    final proc = ProcFs(root: root.path);
    expect(proc.treeMembers(20), {20, 21, 22});
    expect(
      [
        for (final p in [20, 22, 30, 99]) proc.isInTree(p, 20),
      ],
      [true, true, false, false],
    );
    expect(proc.isInTree(99, 99), isFalse, reason: 'gone');
  });

  test('the real /proc: this process in the tree of its parent', () {
    const proc = ProcFs();
    final parent = proc.stat(pid)!.parent;
    expect(proc.treeMembers(parent), contains(pid));
    expect(proc.isInTree(pid, parent), isTrue);
    expect(proc.argv(pid), isNotEmpty);
  }, skip: Platform.isLinux ? false : '/proc is Linux-only');

  test('a record matches its process, not a newer one with the same pid', () {
    stat(42, line('foo', 42));
    final l = LinuxProcess(
      environment: const {},
      proc: ProcFs(root: root.path),
    );
    ProcessIdentity started(int? ticks) => ProcessIdentity(
      pid: 42,
      scope: const ProcessScope.group(42),
      startTimeTicks: ticks,
    );
    expect(l.matches(started(777)), isTrue);
    expect(l.matches(started(null)), isTrue);
    expect(l.matches(started(778)), isFalse);
  });

  test(
    'a launched process is followed in its own group, not the launcher\'s',
    () async {
      final l = LinuxProcess(environment: const {});
      final res = await l.launch(
        const MenuEntry(
          id: 's',
          title: 'S',
          exec: 'sleep',
          args: ['5'],
        ).toCatalogApplication(),
      );
      addTearDown(() => Process.killPid(res.pid));
      expect(res.scope, ProcessScope.group(res.pid));
      expect(l.windowPids(res.scope), {res.pid});
    },
    skip: Platform.isLinux ? false : 'setsid is Linux-only',
  );

  test('a real process group is paused, resumed and terminated', () async {
    final l = LinuxProcess(environment: const {});
    final res = await l.launch(
      const MenuEntry(
        id: 's',
        title: 'S',
        exec: 'sleep',
        args: ['30'],
      ).toCatalogApplication(),
    );
    addTearDown(() => Process.killPid(res.pid, ProcessSignal.sigkill));
    expect(l.matches(res.identity), isTrue);
    expect(l.pause(res.scope), isTrue);
    expect(l.isAlive(res.scope), isTrue);
    // A frozen process still exits: terminate() wakes it up.
    await l.terminate(res.scope, const Duration(seconds: 5));
    expect(l.isAlive(res.scope), isFalse);
  }, skip: Platform.isLinux ? false : 'setsid is Linux-only');
}
