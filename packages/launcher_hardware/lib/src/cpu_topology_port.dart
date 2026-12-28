// Contract for reading CPU physical/logical topology without OS specifics.

import 'package:launcher_hardware/src/cpu_topology_service.dart'
    show CpuTopology;

export 'package:launcher_hardware/src/cpu_topology_service.dart'
    show CpuTopology;

/// Port exposing the host CPU topology grouped by physical core.
abstract interface class CpuTopologyPort {
  Future<CpuTopology> read();
}

/// Fallback when CPU topology cannot be inspected on the current platform.
class UnsupportedCpuTopology implements CpuTopologyPort {
  const UnsupportedCpuTopology();

  @override
  Future<CpuTopology> read() async => CpuTopology.empty;
}
