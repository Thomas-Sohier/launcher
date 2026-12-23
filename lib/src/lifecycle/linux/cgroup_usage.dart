// La consommation d'une application, lue dans les comptes de son cgroup : aucun
// parcours de `/proc`.

import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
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
  Future<ProcessUsage?> read(ProcessScope scope) async {
    final group = await _cgroups.ofAsync(scope.id);
    if (group == null) return null;
    final directory = p.join(_root, _relativeCgroup(group));
    final cpu = await _field(p.join(directory, 'cpu.stat'), 'usage_usec');
    if (cpu == null) return null;
    return ProcessUsage(
      cpuTime: Duration(microseconds: cpu),
      memoryBytes: await _memory(directory),
    );
  }

  static String _relativeCgroup(String group) =>
      group.startsWith('/') ? group.substring(1) : group;

  /// `memory.current` minus the inactive file cache, as container tools do:
  /// the kernel takes that cache back before the game would miss memory.
  Future<int?> _memory(String directory) async {
    final current = int.tryParse(
      (await _read(p.join(directory, 'memory.current'))).trim(),
    );
    final cache = await _field(
      p.join(directory, 'memory.stat'),
      'inactive_file',
    );
    if (current == null || cache == null) return null;
    return max(0, current - cache);
  }

  /// The value of the line `key value` of [path].
  Future<int?> _field(String path, String key) async {
    for (final line in (await _read(path)).split('\n')) {
      if (line.startsWith('$key ')) {
        return int.tryParse(line.substring(key.length + 1).trim());
      }
    }
    return null;
  }

  /// Empty when the file is missing (controller off) or its group just went.
  Future<String> _read(String path) async {
    try {
      return await File(path).readAsString();
    } on FileSystemException {
      return '';
    }
  }
}
