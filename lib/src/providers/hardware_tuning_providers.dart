// Hardware tuning ports (CPU max frequency, APU 3-tier power/thermal limits,
// GPU clock range), Riverpod-wrapped.
//
// The only place that selects platform backends for [CpuFreqPort],
// [ApuPowerPort], and [GpuClockRangePort].

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

export 'package:launcher_hardware/launcher_hardware.dart'
    show ApuPowerCapabilities, ApuPowerLimits, CpuFreqRange, GpuClockBounds;

CpuFreqPort platformCpuFreq() {
  if (Platform.isLinux) return LinuxCpuFreq();
  return const UnsupportedCpuFreq();
}

ApuPowerPort platformApuPower() {
  if (Platform.isLinux) return LinuxApuPower();
  return const UnsupportedApuPower();
}

GpuClockRangePort platformGpuClockRange() {
  if (Platform.isLinux) return LinuxGpuClockRange();
  return const UnsupportedGpuClockRange();
}

/// Factories of the default backends; swapped by `test/flutter_test_config.dart`.
CpuFreqPort Function() createCpuFreqPort = platformCpuFreq;
ApuPowerPort Function() createApuPowerPort = platformApuPower;
GpuClockRangePort Function() createGpuClockRangePort = platformGpuClockRange;

final cpuFreqPortProvider = Provider<CpuFreqPort>((ref) {
  final port = createCpuFreqPort();
  ref.onDispose(() => unawaited(port.dispose()));
  return port;
});

final apuPowerPortProvider = Provider<ApuPowerPort>((ref) {
  final port = createApuPowerPort();
  ref.onDispose(() => unawaited(port.dispose()));
  return port;
});

final gpuClockRangePortProvider = Provider<GpuClockRangePort>((ref) {
  final port = createGpuClockRangePort();
  ref.onDispose(() => unawaited(port.dispose()));
  return port;
});

/// Current CPU frequency bounds and cap, or null when unsupported/unreadable.
final cpuFreqRangeProvider = FutureProvider<CpuFreqRange?>((ref) async {
  final port = ref.watch(cpuFreqPortProvider);
  try {
    if (!await port.isAvailable()) return null;
    return await port.read();
  } on Object catch (e) {
    Log.perf.warning('cpu freq: read failed', e);
    return null;
  }
});

/// Supported APU power/thermal capabilities and safe bounds.
final apuPowerCapabilitiesProvider = FutureProvider<ApuPowerCapabilities>((
  ref,
) async {
  final port = ref.watch(apuPowerPortProvider);
  try {
    return await port.capabilities();
  } on Object catch (e) {
    Log.perf.warning('apu power: capabilities read failed', e);
    return ApuPowerCapabilities.unsupported;
  }
});

/// Current APU power/thermal limits, or null when unsupported/unreadable.
final apuPowerLimitsProvider = FutureProvider<ApuPowerLimits?>((ref) async {
  final port = ref.watch(apuPowerPortProvider);
  try {
    final caps = await port.capabilities();
    if (!caps.isSupported) return null;
    return await port.read();
  } on Object catch (e) {
    Log.perf.warning('apu power: limits read failed', e);
    return null;
  }
});

/// Current GPU clock range bounds and configuration, or null when unsupported.
final gpuClockBoundsProvider = FutureProvider<GpuClockBounds?>((ref) async {
  final port = ref.watch(gpuClockRangePortProvider);
  try {
    if (!await port.isAvailable()) return null;
    return await port.read();
  } on Object catch (e) {
    Log.perf.warning('gpu clock range: read failed', e);
    return null;
  }
});
