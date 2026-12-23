import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/cpu_affinity/cpu_topology_port.dart';
import 'package:switch_launcher/src/features/cpu_affinity/linux_cpu_topology.dart';

const String _defaultSysCpuRoot = '/sys/devices/system/cpu';

/// Parses a Linux sysfs CPU list (e.g. `0,8`, `0-1`, `0-1,4-5`, `0,2,8,10`)
/// into a sorted, deduplicated list of logical CPU IDs.
List<int> parseCpuList(String raw) {
  final ids = <int>{};
  for (final token in raw.split(',')) {
    final trimmed = token.trim();
    if (trimmed.isEmpty) continue;
    final dashIndex = trimmed.indexOf('-');
    if (dashIndex == -1) {
      final id = int.tryParse(trimmed);
      if (id != null && id >= 0) {
        ids.add(id);
      }
      continue;
    }
    if (trimmed.indexOf('-', dashIndex + 1) != -1) continue;
    final start = int.tryParse(trimmed.substring(0, dashIndex).trim());
    final end = int.tryParse(trimmed.substring(dashIndex + 1).trim());
    if (start == null || end == null || start < 0 || end < start) continue;
    for (var id = start; id <= end; id++) {
      ids.add(id);
    }
  }
  final sorted = ids.toList()..sort();
  return List.unmodifiable(sorted);
}

/// Builds a [CpuTopology] from raw `thread_siblings_list` file contents.
///
/// Each sibling group is sorted ascending, duplicate groups are removed, and
/// physical cores are sorted by their first logical CPU ID.
CpuTopology buildTopologyFromSiblings(Iterable<String> rawLists) {
  final seen = <String>{};
  final cores = <List<int>>[];
  for (final raw in rawLists) {
    final cpus = parseCpuList(raw);
    if (cpus.isEmpty) continue;
    final key = cpus.join(',');
    if (seen.add(key)) {
      cores.add(cpus);
    }
  }
  cores.sort((a, b) => a.first.compareTo(b.first));
  if (cores.isEmpty) return CpuTopology.empty;
  return CpuTopology(cores);
}

/// Detected CPU topology grouped by physical core.
@immutable
class CpuTopology {
  CpuTopology(List<List<int>> cores)
    : cores = List.unmodifiable(cores.map(List<int>.unmodifiable));

  const CpuTopology._empty() : cores = const [];

  /// Empty topology used when sysfs cannot be read or contains no data.
  static const CpuTopology empty = CpuTopology._empty();

  /// Logical CPU IDs grouped by physical core.
  ///
  /// Each inner list is sorted ascending; the outer list is sorted by each
  /// group's first logical CPU ID.
  final List<List<int>> cores;

  int get physicalCoreCount => cores.length;

  int get logicalCoreCount =>
      cores.fold<int>(0, (sum, core) => sum + core.length);

  bool get isEmpty => cores.isEmpty;

  bool get isNotEmpty => cores.isNotEmpty;

  /// Returns the logical CPU IDs for the first [physicalCores] physical cores.
  ///
  /// When [smtEnabled] is false, only the primary logical thread (`core.first`)
  /// is returned for each selected physical core.
  List<int> logicalCpusFor({
    required int physicalCores,
    bool smtEnabled = true,
  }) {
    if (physicalCores <= 0 || cores.isEmpty) return const [];
    final count = physicalCores.clamp(1, cores.length);
    final result = <int>[];
    for (var i = 0; i < count; i++) {
      final core = cores[i];
      if (core.isEmpty) continue;
      if (smtEnabled) {
        result.addAll(core);
      } else {
        result.add(core.first);
      }
    }
    return List.unmodifiable(result);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! CpuTopology || other.cores.length != cores.length) {
      return false;
    }
    for (var i = 0; i < cores.length; i++) {
      if (!listEquals(cores[i], other.cores[i])) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(cores.map(Object.hashAll));

  @override
  String toString() =>
      'CpuTopology(${physicalCoreCount}C/${logicalCoreCount}T: $cores)';
}

/// Reads Linux CPU topology from `/sys/devices/system/cpu` without hotplug.
class CpuTopologyService implements CpuTopologyPort {
  const CpuTopologyService({this.sysCpuRoot = _defaultSysCpuRoot});

  final String sysCpuRoot;

  /// Reads `cpu*/topology/thread_siblings_list` and returns the parsed topology.
  ///
  /// Falls back to [CpuTopology.empty] if [sysCpuRoot] is missing or unreadable.
  @override
  Future<CpuTopology> read() => LinuxCpuTopology(sysCpuRoot: sysCpuRoot).read();
}
