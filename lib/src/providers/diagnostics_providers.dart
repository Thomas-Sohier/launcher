// Diagnostics backend selection (log reader, system health, rescue actions),
// Riverpod-wrapped.
//
// This is the *only* file that inspects `Platform.isLinux` for the diagnostics
// ports. Every backend is overridable in tests via factory hooks or
// `ProviderScope(overrides: [...])`.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_inputplumber/launcher_input_inputplumber.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/diagnostics/application/file_log_reader.dart';
import 'package:switch_launcher/src/features/diagnostics/application/linux_rescue.dart';
import 'package:switch_launcher/src/features/diagnostics/application/linux_system_health.dart';
import 'package:switch_launcher/src/features/diagnostics/application/log_reader_port.dart';
import 'package:switch_launcher/src/features/diagnostics/application/module_probe_service.dart';
import 'package:switch_launcher/src/features/diagnostics/application/rescue_port.dart';
import 'package:switch_launcher/src/features/diagnostics/application/system_health_port.dart';
import 'package:switch_launcher/src/features/diagnostics/models/health_check.dart';
import 'package:switch_launcher/src/features/diagnostics/models/module_status.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/dbus_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/logging/log_sink.dart';
import 'package:switch_launcher/src/shared/system/state_root.dart';

InputPlumberInputService? _extractInputPlumber(InputService service) {
  if (service is InputPlumberInputService) return service;
  if (service is HybridInputService) {
    final primary = service.primary;
    if (primary is InputPlumberInputService) return primary;
  }
  return null;
}

LogReaderPort platformLogReader() {
  if (Platform.isLinux) {
    return FileLogReader(logPath: defaultLogFilePath(Platform.environment));
  }
  return const UnsupportedLogReader();
}

SystemHealthPort platformSystemHealth({required bool inputPlumberAvailable}) {
  if (Platform.isLinux) {
    return LinuxSystemHealth(
      isInputPlumberAvailable: () => inputPlumberAvailable,
    );
  }
  return const UnsupportedSystemHealth();
}

RescuePort platformRescue({
  required Future<void> Function()? onResetController,
  required String configDir,
}) {
  if (Platform.isLinux) {
    return LinuxRescue(
      configDir: configDir,
      stateDir: launcherStateRoot(Platform.environment),
      onResetController: onResetController,
    );
  }
  return const UnsupportedRescue();
}

/// Default backend factories; swapped in `test/flutter_test_config.dart` so
/// tests never read host logs, run host commands, or touch host config/state.
LogReaderPort Function() createLogReaderPort = platformLogReader;

SystemHealthPort Function({required bool inputPlumberAvailable})
createSystemHealthPort = platformSystemHealth;

RescuePort Function({
  required Future<void> Function()? onResetController,
  required String configDir,
})
createRescuePort = platformRescue;

final logReaderPortProvider = Provider<LogReaderPort>(
  (_) => createLogReaderPort(),
);

final systemHealthPortProvider = Provider<SystemHealthPort>((ref) {
  final inputPlumberAvailable = ref.watch(inputPlumberPresentProvider);
  return createSystemHealthPort(inputPlumberAvailable: inputPlumberAvailable);
});

final rescuePortProvider = Provider<RescuePort>((ref) {
  final inputPlumber = _extractInputPlumber(ref.watch(inputServiceProvider));
  final configDir = p.dirname(ref.watch(configLoaderProvider).configPath);
  return createRescuePort(
    onResetController: inputPlumber?.reset,
    configDir: configDir,
  );
});

/// Runs system health checks when the Health sub-page opens and disposes when
/// closed. Call `ref.read(systemHealthProvider.notifier).refresh()` to re-run.
final systemHealthProvider =
    AsyncNotifierProvider.autoDispose<
      SystemHealthNotifier,
      List<HealthCheckItem>
    >(SystemHealthNotifier.new);

class SystemHealthNotifier extends AsyncNotifier<List<HealthCheckItem>> {
  @override
  Future<List<HealthCheckItem>> build() =>
      ref.watch(systemHealthPortProvider).runChecks();

  Future<void> refresh() async {
    state = const AsyncLoading();
    final result = await AsyncValue.guard(
      () => ref.read(systemHealthPortProvider).runChecks(),
    );
    if (!ref.mounted) return;
    state = result;
  }
}

ModuleProbeService? platformModuleProbe({required DBusHub dbus}) {
  if (Platform.isLinux) {
    return ModuleProbeService(programs: ProgramProbe(), dbus: dbus);
  }
  return null;
}

/// Default module probe factory; swapped in `test/flutter_test_config.dart` so
/// tests never inspect host PATH or D-Bus.
ModuleProbeService? Function({required DBusHub dbus}) createModuleProbe =
    platformModuleProbe;

/// Availability of optional host binaries and D-Bus services shown beneath
/// the main checks in Settings › System › System health.
final moduleStatusesProvider = FutureProvider.autoDispose<List<ModuleStatus>>((
  ref,
) async {
  final probe = createModuleProbe(dbus: ref.watch(dbusHubProvider));
  if (probe == null) return const [];
  return probe.probeAll();
});
