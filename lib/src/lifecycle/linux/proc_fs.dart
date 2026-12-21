// Lecture de `/proc` : seul endroit qui connaît ses fichiers et leur format.
// Un processus peut disparaître à tout instant : une lecture impossible rend
// null (ou rien), jamais une exception.

import 'dart:io';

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
    final content = _read(pid, 'stat');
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

  Set<int> groupMembers(int pgid) => {
    for (final pid in pids())
      if (stat(pid)?.pgid == pgid) pid,
  };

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
    try {
      return File('$_root/$pid/$file').readAsStringSync();
    } on FileSystemException {
      return null;
    }
  }

  /// Le nom de commande peut contenir espaces et parenthèses : on repart de la
  /// dernière `)`. Le suffixe commence au champ 3 (état) : ppid = index 1,
  /// pgrp = index 2, starttime (champ 22) = index 19.
  static ProcStat? _parseStat(String content) {
    final close = content.lastIndexOf(')');
    if (close < 0 || close + 2 > content.length) return null;
    final fields = content.substring(close + 2).trim().split(' ');
    if (fields.length < 3) return null;
    final parent = int.tryParse(fields[1]);
    final pgid = int.tryParse(fields[2]);
    if (parent == null || pgid == null) return null;
    return (
      parent: parent,
      pgid: pgid,
      startTime: fields.length > 19 ? int.tryParse(fields[19]) : null,
    );
  }
}
