// What the pages that show the machine read from it when they open: one loader,
// which says what it reads, and one memory of what has been read.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/connectivity/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_provider.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/epp_providers.dart';

enum MachineReading {
  /// Brightness, volume and power controls.
  levels,

  /// Display settings and performance overlay.
  display,
  audioRoutes,
  toggles,
  padSensors,
  epp,
  enhancements,
  connectivity,
}

/// What has been read at least once: before that, nothing is declared
/// unavailable.
final machineReadingsProvider =
    NotifierProvider<MachineReadings, Set<MachineReading>>(MachineReadings.new);

class MachineReadings extends Notifier<Set<MachineReading>> {
  @override
  Set<MachineReading> build() => const {};

  /// Reads [what], and nothing else. A reading already under way is given in
  /// [started] and only waited for.
  Future<void> read(
    Set<MachineReading> what, {
    Map<MachineReading, Future<void>> started = const {},
  }) async {
    await Future.wait([
      for (final reading in what) started[reading] ?? _read(reading),
    ]);
    if (ref.mounted) markRead(what);
  }

  void markRead(Set<MachineReading> what) {
    if (state.containsAll(what)) return;
    state = Set.unmodifiable({...state, ...what});
  }

  Future<void> _read(MachineReading reading) => switch (reading) {
    MachineReading.levels => ref.read(quickSettingsProvider.notifier).load(),
    MachineReading.display => ref.read(perfMenuProvider.notifier).refreshLive(),
    MachineReading.audioRoutes =>
      ref.read(audioRoutesProvider.notifier).refresh(),
    MachineReading.toggles =>
      ref.read(systemTogglesProvider.notifier).refresh(),
    MachineReading.padSensors => ref.read(padSensorsProvider.notifier).load(),
    MachineReading.epp => ref.read(eppStateProvider.notifier).refresh(),
    MachineReading.enhancements =>
      ref.read(missingEnhancementsProvider.notifier).refresh(),
    MachineReading.connectivity =>
      ref.read(connectivityProvider.notifier).load(),
  };
}
