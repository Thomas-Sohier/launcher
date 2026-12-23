// Branchement du relevé des images lentes sur Flutter : quel écran est
// affiché, et les temps que le moteur rapporte par paquets. Aucune minuterie.

import 'dart:ui' show FramePhase;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/diagnostics/frame_stats.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// L'écran affiché, déduit du shell, des modales et du cycle de vie.
final frameContextProvider = Provider<FrameContext>((ref) {
  if (ref.watch(modalProvider) is QuickMenuState) return FrameContext.quickMenu;
  if (ref.watch(overlayProvider) != null) return FrameContext.guide;
  switch (ref.watch(shellControllerProvider)) {
    case ShellMode.settings:
    case ShellMode.gameConfig:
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
  // Timings wait for the rate the screen really runs at: the one the engine
  // announces stays at the panel's maximum when the compositor limits it.
  // Cached until the screen context or FPS limit changes to avoid querying X11
  // on every timing batch.
  final display = ref.read(displayPerfPortProvider);
  final waiting = <FrameTiming>[];
  var reading = false;
  var rateStale = true;
  int? activeRate;

  ref.listen(frameContextProvider, (_, context) {
    final scheduler = SchedulerBinding.instance;
    final current = scheduler.platformDispatcher.frameData.frameNumber;
    // Changé pendant une image : elle montre déjà le nouvel écran.
    final during = scheduler.schedulerPhase != SchedulerPhase.idle;
    stats.enter(context, fromFrame: during ? current : current + 1);
    rateStale = true;
  }, fireImmediately: true);

  ref.listen(perfMenuProvider.select((s) => s.display.fpsLimit), (_, __) {
    rateStale = true;
  });

  void drain() {
    final budget = frameBudget(activeRate?.toDouble() ?? _refreshRate());
    for (final timing in waiting) {
      stats.add((
        number: timing.frameNumber,
        start: Duration(
          microseconds: timing.timestampInMicroseconds(FramePhase.vsyncStart),
        ),
        build: timing.buildDuration,
        raster: timing.rasterDuration,
      ), budget);
    }
    waiting.clear();
  }

  Future<void> onTimings(List<FrameTiming> timings) async {
    waiting.addAll(timings);
    if (!rateStale) {
      if (!reading) drain();
      return;
    }
    if (reading) return;
    reading = true;
    rateStale = false;
    try {
      activeRate = await display.readActiveRate();
    } on Object catch (e) {
      Log.frames.fine('screen rate not read', e);
    }
    reading = false;
    if (ref.mounted) drain();
  }

  SchedulerBinding.instance.addTimingsCallback(onTimings);
  ref.onDispose(() {
    SchedulerBinding.instance.removeTimingsCallback(onTimings);
    drain();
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
