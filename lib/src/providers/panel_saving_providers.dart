// Backlight saving of the built-in panel: the only place that knows which
// backends exist, and what keeps the panel at the level the player chose while
// on battery.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/battery/application/linux_panel_saving.dart';
import 'package:switch_launcher/src/features/battery/application/panel_saving_port.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/async/latest_wins.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

PanelSavingPort platformPanelSaving() =>
    Platform.isLinux ? LinuxPanelSaving() : const UnsupportedPanelSaving();

/// Factory of the default backend; `test/flutter_test_config.dart` swaps it.
PanelSavingPort Function() createPanelSavingPort = platformPanelSaving;

final panelSavingPortProvider = Provider<PanelSavingPort>(
  (_) => createPanelSavingPort(),
);

final panelSavingSupportedProvider = FutureProvider<bool>(
  (ref) => ref.watch(panelSavingPortProvider).isSupported(),
);

/// The level in force: the chosen one on battery, none on mains power.
final _wantedLevelProvider = Provider<int?>((ref) {
  final pluggedIn = ref.watch(
    batteryStatusProvider.select((b) => b?.pluggedIn),
  );
  final level = ref.watch(
    settingsProvider.select((s) => s.energy.panelSavingLevel),
  );
  return switch (pluggedIn) {
    null => null,
    true => 0,
    false => level,
  };
});

/// Mounted by the shell. Writes nothing until the player has chosen a level:
/// the panel keeps what the system gave it.
final panelSavingSyncProvider = Provider<void>((ref) {
  final port = ref.watch(panelSavingPortProvider);
  int? applied;
  final writes = LatestWins<int>((level) async {
    if (!ref.mounted || !await port.isSupported() || level == applied) return;
    try {
      await port.setLevel(level);
      applied = level;
    } on PanelSavingException catch (e) {
      if (!ref.mounted) return;
      final strings = ref.read(stringsProvider);
      ref.read(toastProvider.notifier).error(strings.text(e.message));
    }
  });
  ref.listen(_wantedLevelProvider, (_, level) {
    if (level == null) return;
    final chosen = ref.read(settingsProvider).energy.panelSavingLevel;
    if (level == 0 && chosen == 0 && applied == null) return;
    unawaited(writes(level));
  }, fireImmediately: true);
});
