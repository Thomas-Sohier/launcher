// Linux implementation of [CpuTopologyPort] reading `/sys/devices/system/cpu`.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/cpu_affinity/cpu_topology_port.dart';
import 'package:switch_launcher/src/features/cpu_affinity/cpu_topology_service.dart';

const String _defaultSysCpuRoot = '/sys/devices/system/cpu';
final RegExp _cpuDirPattern = RegExp(r'^cpu\d+$');

class LinuxCpuTopology implements CpuTopologyPort {
  const LinuxCpuTopology({this.sysCpuRoot = _defaultSysCpuRoot});

  final String sysCpuRoot;

  /// Reads `cpu*/topology/thread_siblings_list` and returns the parsed topology.
  ///
  /// Falls back to [CpuTopology.empty] if [sysCpuRoot] is missing or unreadable.
  @override
  Future<CpuTopology> read() async {
    final rootDir = Directory(sysCpuRoot);
    final rawLists = <String>[];
    try {
      await for (final entity in rootDir.list(followLinks: false)) {
        if (entity is! Directory) continue;
        final name = p.basename(entity.path);
        if (!_cpuDirPattern.hasMatch(name)) continue;
        final siblingsFile = File(
          p.join(entity.path, 'topology', 'thread_siblings_list'),
        );
        try {
          rawLists.add(await siblingsFile.readAsString());
        } on FileSystemException {
          continue;
        }
      }
    } on FileSystemException {
      return CpuTopology.empty;
    }
    return buildTopologyFromSiblings(rawLists);
  }
}
