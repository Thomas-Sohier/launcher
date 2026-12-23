// Lecture de `/proc` : seul endroit qui connaît ses fichiers et leur format.
// Un processus peut disparaître à tout instant : une lecture impossible rend
// null (ou rien), jamais une exception.
//
// Un parcours ouvre un fichier par processus, parfois sur le thread qui
// dessine : lecture directe par la libc, `stat` analysé octet par octet.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:launcher_linux_ffi/small_file.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';

/// Champs utiles de `/proc/<pid>/stat`.
typedef ProcStat = ({int parent, int pgid, int? startTime});

class ProcFs {
  const ProcFs({String root = '/proc'}) : _root = root;

  final String _root;

  Iterable<int> pids() sync* {
    final List<FileSystemEntity> entries;
    try {
      entries = Directory(_root).listSync();
    } on FileSystemException {
      return;
    }
    for (final entry in entries) {
      final pid = int.tryParse(entry.path.split('/').last);
      if (pid != null) yield pid;
    }
  }

  ProcStat? stat(int pid) {
    final content = _readBytes(pid, 'stat');
    return content == null ? null : _parseStat(content);
  }

  /// Arguments de la commande, vide si illisible.
  List<String> argv(int pid) =>
      _read(pid, 'cmdline')?.split('\u0000') ?? const [];

  /// Variable [name] de l'environnement initial du processus. [readable] est
  /// faux quand cet environnement n'a pas pu être lu.
  ({bool readable, String? value}) environmentVariable(int pid, String name) {
    final content = _read(pid, 'environ');
    if (content == null) return (readable: false, value: null);
    final prefix = '$name=';
    for (final entry in content.split('\u0000')) {
      if (entry.startsWith(prefix)) {
        return (readable: true, value: entry.substring(prefix.length));
      }
    }
    return (readable: true, value: null);
  }

  /// Last field of `NSpid:` in `/proc/<pid>/status`: the pid in the innermost
  /// namespace; null when the process is not in a nested one.
  int? namespacedPid(int pid) {
    for (final line in _read(pid, 'status')?.split('\n') ?? const <String>[]) {
      if (!line.startsWith('NSpid:')) continue;
      final ids = line.substring('NSpid:'.length).trim().split(RegExp(r'\s+'));
      return ids.length > 1 ? int.tryParse(ids.last) : null;
    }
    return null;
  }

  /// Path of the process's cgroup (v2) below the mount point, or null.
  String? cgroup(int pid) => _cgroupIn(_read(pid, 'cgroup') ?? '');

  /// [cgroup] without blocking the calling isolate, for periodic readings.
  Future<String?> cgroupAsync(int pid) async {
    try {
      return _cgroupIn(
        await File(p.join(_root, '$pid', 'cgroup')).readAsString(),
      );
    } on FileSystemException {
      return null;
    }
  }

  static String? _cgroupIn(String content) {
    for (final line in content.split('\n')) {
      if (line.startsWith('0::/')) return line.substring(3);
    }
    return null;
  }

  Set<int> members(ProcessScope scope) =>
      scope.isTree ? treeMembers(scope.id) : groupMembers(scope.id);

  Set<int> groupMembers(int pgid) => {
    for (final pid in pids())
      if (stat(pid)?.pgid == pgid) pid,
  };

  /// True when [pid] is [root] or one of its descendants.
  bool isInTree(int pid, int root) {
    final seen = <int>{};
    int? current = pid;
    while (current != null && current > 0 && seen.add(current)) {
      final parent = stat(current)?.parent;
      if (current == root) return parent != null;
      current = parent;
    }
    return false;
  }

  /// [root] and all its descendants.
  Set<int> treeMembers(int root) {
    final children = <int, List<int>>{};
    for (final pid in pids()) {
      final parent = stat(pid)?.parent;
      if (parent != null) (children[parent] ??= []).add(pid);
    }
    final tree = <int>{};
    final pending = [root];
    while (pending.isNotEmpty) {
      final pid = pending.removeLast();
      if (tree.add(pid)) pending.addAll(children[pid] ?? const []);
    }
    return tree;
  }

  String? _read(int pid, String file) {
    final content = _readBytes(pid, file);
    return content == null ? null : utf8.decode(content, allowMalformed: true);
  }

  Uint8List? _readBytes(int pid, String file) {
    final path = p.join(_root, '$pid', file);
    if (Platform.isLinux) return readSmallFile(path);
    // Another system only reads the made-up /proc of a test.
    try {
      return File(path).readAsBytesSync();
    } on FileSystemException {
      return null;
    }
  }

  /// Le nom de commande peut contenir espaces et parenthèses : on repart de la
  /// dernière `)`. Le suffixe commence au champ 3 (état) : ppid = index 1,
  /// pgrp = index 2, starttime (champ 22) = index 19.
  static ProcStat? _parseStat(Uint8List content) {
    const space = 0x20, zero = 0x30, nine = 0x39;
    final close = content.lastIndexOf(0x29);
    if (close < 0) return null;
    int? parent, pgid, startTime;
    var at = close + 2;
    for (var field = 0; field <= 19 && at < content.length; field++) {
      var value = 0;
      var digits = 0;
      for (; at < content.length && content[at] != space; at++) {
        final c = content[at];
        if (c < zero || c > nine) continue;
        value = value * 10 + c - zero;
        digits++;
      }
      at++;
      if (digits == 0) continue;
      if (field == 1) parent = value;
      if (field == 2) pgid = value;
      if (field == 19) startTime = value;
    }
    if (parent == null || pgid == null) return null;
    return (parent: parent, pgid: pgid, startTime: startTime);
  }
}
