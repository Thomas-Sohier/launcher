// Branchement du relevé des images lentes sur Flutter : quel écran est
// affiché, et les temps que le moteur rapporte par paquets. Aucune minuterie.

import 'dart:ui' show FramePhase;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/shared/diagnostics/frame_stats.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// L'écran affiché, déduit du shell, des modales et du cycle de vie.
final frameContextProvider = Provider<FrameContext>((ref) {
  if (ref.watch(modalProvider) is QuickMenuState) return FrameContext.quickMenu;
  if (ref.watch(overlayProvider) != null) return FrameContext.guide;
  switch (ref.watch(shellControllerProvider)) {
    case ShellMode.settings:
      return FrameContext.settings;
    case ShellMode.controllers:
      return FrameContext.controllers;
    case ShellMode.home:
      break;
  }
  final launching = ref.watch(
    lifecycleSnapshotProvider.select((s) => s.value?.launching ?? false),
  );
  if (launching) return FrameContext.launch;
  return ref.watch(applicationOnScreenProvider)
      ? FrameContext.game
      : FrameContext.home;
});

/// Lu une fois au démarrage ; vit autant que l'application.
final frameMonitorProvider = Provider<void>((ref) {
  final stats = FrameStats(
    // Dans le budget : visible en debug seulement.
    report: (summary) => summary.overBudget > 0
        ? Log.frames.info('$summary')
        : Log.frames.fine('$summary'),
  );
  ref.listen(frameContextProvider, (_, context) {
    final scheduler = SchedulerBinding.instance;
    final current = scheduler.platformDispatcher.frameData.frameNumber;
    // Changé pendant une image : elle montre déjà le nouvel écran.
    final during = scheduler.schedulerPhase != SchedulerPhase.idle;
    stats.enter(context, fromFrame: during ? current : current + 1);
  }, fireImmediately: true);

  void onTimings(List<FrameTiming> timings) {
    final budget = frameBudget(_refreshRate());
    for (final timing in timings) {
      stats.add((
        number: timing.frameNumber,
        start: Duration(
          microseconds: timing.timestampInMicroseconds(FramePhase.vsyncStart),
        ),
        build: timing.buildDuration,
        raster: timing.rasterDuration,
      ), budget);
    }
  }

  SchedulerBinding.instance.addTimingsCallback(onTimings);
  ref.onDispose(() {
    SchedulerBinding.instance.removeTimingsCallback(onTimings);
    stats.flush();
  });
});

/// 0 quand l'écran n'est pas connu.
double _refreshRate() {
  try {
    final view = WidgetsBinding.instance.platformDispatcher.implicitView;
    return view?.display.refreshRate ?? 0;
  } catch (_) {
    return 0;
  }
}
