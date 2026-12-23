import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Strategy that applies a CPU affinity restriction to an [ApplicationLaunchSpec].
abstract interface class CpuAffinityStrategy {
  ApplicationLaunchSpec apply(ApplicationLaunchSpec spec, List<int> cpuIds);
}

/// Leaves the launch specification untouched.
class NoopCpuAffinityStrategy implements CpuAffinityStrategy {
  const NoopCpuAffinityStrategy();

  @override
  ApplicationLaunchSpec apply(ApplicationLaunchSpec spec, List<int> cpuIds) =>
      spec;
}

/// Applies CPU affinity to Wine/Proton/umu-run launches via `WINE_CPU_TOPOLOGY`.
class WineCpuAffinityStrategy implements CpuAffinityStrategy {
  const WineCpuAffinityStrategy();

  @override
  ApplicationLaunchSpec apply(ApplicationLaunchSpec spec, List<int> cpuIds) {
    if (cpuIds.isEmpty) return spec;
    final topology = '${cpuIds.length}:${cpuIds.join(',')}';
    final environment = Map<String, String>.of(spec.environment)
      ..['WINE_CPU_TOPOLOGY'] = topology;
    return spec.copyWith(environment: Map.unmodifiable(environment));
  }
}

/// Applies CPU affinity to native launches via `systemd-run` or `taskset`.
class NativeCpuAffinityStrategy implements CpuAffinityStrategy {
  NativeCpuAffinityStrategy({bool Function(String command)? commandExists})
    : _commandExists = commandExists ?? _defaultCommandExists;

  final bool Function(String command) _commandExists;

  @override
  ApplicationLaunchSpec apply(ApplicationLaunchSpec spec, List<int> cpuIds) {
    if (cpuIds.isEmpty) return spec;
    final cpus = cpuIds.join(',');
    if (_commandExists('systemd-run')) {
      return spec.copyWith(
        executable: 'systemd-run',
        arguments: [
          '--user',
          '--scope',
          '-p',
          'AllowedCPUs=$cpus',
          '--',
          spec.executable,
          ...spec.arguments,
        ],
      );
    }
    if (_commandExists('taskset')) {
      return spec.copyWith(
        executable: 'taskset',
        arguments: ['-c', cpus, spec.executable, ...spec.arguments],
      );
    }
    Log.process.warning(
      'No CPU affinity tool found (systemd-run/taskset); launching '
      '${spec.executable} without CPU restriction',
    );
    return spec;
  }
}

/// Picks the appropriate [CpuAffinityStrategy] for [spec].
CpuAffinityStrategy selectCpuAffinityStrategy(
  ApplicationLaunchSpec spec, {
  String exeRunner = '',
  bool Function(String command)? commandExists,
}) {
  if (spec.steamAppId != null) {
    return const NoopCpuAffinityStrategy();
  }
  if (_isWineOrProtonLaunch(spec, exeRunner: exeRunner)) {
    return const WineCpuAffinityStrategy();
  }
  return NativeCpuAffinityStrategy(commandExists: commandExists);
}

bool _isWineOrProtonLaunch(
  ApplicationLaunchSpec spec, {
  required String exeRunner,
}) {
  final executableBase = p.basename(spec.executable).toLowerCase();
  if (executableBase == 'umu-run' ||
      executableBase == 'wine' ||
      executableBase == 'wine64' ||
      executableBase == 'proton' ||
      executableBase.contains('proton')) {
    return true;
  }
  if (exeRunner.isNotEmpty &&
      executableBase == p.basename(exeRunner).toLowerCase()) {
    return true;
  }
  return spec.environment.containsKey('WINEPREFIX') ||
      spec.environment.containsKey('PROTONPATH');
}

bool _defaultCommandExists(String command) {
  final pathEnv = Platform.environment['PATH'];
  if (pathEnv == null || pathEnv.isEmpty) return false;
  for (final dir in pathEnv.split(p.separator == r'\' ? ';' : ':')) {
    if (dir.isEmpty) continue;
    if (File(p.join(dir, command)).existsSync()) {
      return true;
    }
  }
  return false;
}
