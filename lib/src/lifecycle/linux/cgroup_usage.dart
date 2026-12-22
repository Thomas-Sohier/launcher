// La consommation d'une application, lue dans les comptes de son cgroup : aucun
// parcours de `/proc`.

import 'dart:io';
import 'dart:math';

import 'package:switch_launcher/src/lifecycle/linux/app_cgroups.dart';
import 'package:switch_launcher/src/lifecycle/linux/proc_fs.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/lifecycle/ports/usage_port.dart';

class CgroupUsage implements UsagePort {
  CgroupUsage({
    ProcFs proc = const ProcFs(),
    String root = '/sys/fs/cgroup',
    int? launcherPid,
    int? processorCount,
  }) : _cgroups = AppCgroups(proc: proc, root: root, launcherPid: launcherPid),
       _root = root,
       processorCount = processorCount ?? Platform.numberOfProcessors;

  final AppCgroups _cgroups;
  final String _root;

  @override
  final int processorCount;

  @override
  ProcessUsage? read(ProcessScope scope) {
    final group = _cgroups.of(scope.id);
    if (group == null) return null;
    final directory = '$_root$group';
    final cpu = _field('$directory/cpu.stat', 'usage_usec');
    if (cpu == null) return null;
    return ProcessUsage(
      cpuTime: Duration(microseconds: cpu),
      memoryBytes: _memory(directory),
    );
  }

  /// `memory.current` minus the inactive file cache, as container tools do:
  /// the kernel takes that cache back before the game would miss memory.
  int? _memory(String directory) {
    final current = int.tryParse(_read('$directory/memory.current').trim());
    final cache = _field('$directory/memory.stat', 'inactive_file');
    if (current == null || cache == null) return null;
    return max(0, current - cache);
  }

  /// The value of the line `key value` of [path].
  int? _field(String path, String key) {
    for (final line in _read(path).split('\n')) {
      if (line.startsWith('$key ')) {
        return int.tryParse(line.substring(key.length + 1).trim());
      }
    }
    return null;
  }

  /// Empty when the file is missing (controller off) or its group just went.
  String _read(String path) {
    try {
      return File(path).readAsStringSync();
    } on FileSystemException {
      return '';
    }
  }
}
