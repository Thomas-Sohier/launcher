// Smart Dock Mode: detects external displays, blanks the built-in panel, and
// switches the default audio route between internal speakers and HDMI/DP.
//
// The only place that selects a platform backend for [ExternalDisplayPort].

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/audio/application/audio_route_port.dart';
import 'package:switch_launcher/src/features/dock/application/external_display_port.dart';
import 'package:switch_launcher/src/features/dock/application/linux_external_display.dart';
import 'package:switch_launcher/src/features/idle/application/screen_power_port.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

ExternalDisplayPort platformExternalDisplay() {
  if (Platform.isLinux) return LinuxExternalDisplay();
  return const UnsupportedExternalDisplay();
}

/// Factory of the default backend; swapped by `test/flutter_test_config.dart`.
ExternalDisplayPort Function() createExternalDisplayPort =
    platformExternalDisplay;

final externalDisplayPortProvider = Provider<ExternalDisplayPort>((ref) {
  final port = createExternalDisplayPort();
  ref.onDispose(port.dispose);
  return port;
});

final externalDisplayConnectedProvider = StreamProvider<bool>((ref) {
  final port = ref.watch(externalDisplayPortProvider);
  return _watchExternalConnected(port);
});

Stream<bool> _watchExternalConnected(ExternalDisplayPort port) async* {
  yield await port.isExternalConnected();
  yield* port.watchExternalConnected();
}

@immutable
sealed class DockState {
  const DockState();
}

final class Undocked extends DockState {
  const Undocked();
}

final class Docked extends DockState {
  const Docked({this.savedAudioRouteId});

  /// The route to go back to on undocking.
  final String? savedAudioRouteId;

  @override
  bool operator ==(Object other) =>
      other is Docked && other.savedAudioRouteId == savedAudioRouteId;

  @override
  int get hashCode => savedAudioRouteId.hashCode;

  @override
  String toString() => 'Docked(savedAudioRouteId: $savedAudioRouteId)';
}

final dockSyncProvider = NotifierProvider<DockSyncNotifier, DockState>(
  DockSyncNotifier.new,
);

class DockSyncNotifier extends Notifier<DockState> {
  static final RegExp _externalAudioPattern = RegExp(
    r'hdmi|displayport|\bdp\b',
    caseSensitive: false,
  );

  Future<void> _pending = Future<void>.value();

  /// The port that switched the internal panel off, until it is on again.
  /// The only record of it, and outside [state] for onDispose to read: an
  /// interrupted docking or a failed switch-on can leave the panel dark while
  /// [Undocked].
  ScreenPowerPort? _darkPanel;

  @override
  DockState build() {
    ref.onDispose(() => unawaited(_relight()));

    ref.listen<bool>(
      externalDisplayConnectedProvider.select((s) => s.value ?? false),
      (_, __) => _scheduleSync(),
      fireImmediately: true,
    );
    ref.listen<bool>(
      settingsProvider.select((s) => s.energy.smartDock),
      (_, __) => _scheduleSync(),
    );

    return const Undocked();
  }

  void _scheduleSync() {
    // A failure must not end the chain: undocking has to stay possible.
    _pending = _pending.then((_) => _sync()).catchError((
      Object e,
      StackTrace s,
    ) {
      Log.app.warning('dock: sync failed', e, s);
    });
  }

  Future<void> _sync() async {
    if (!ref.mounted) return;
    final enabled = ref.read(settingsProvider).energy.smartDock;
    final connected = ref.read(externalDisplayConnectedProvider).value ?? false;
    final shouldDock = enabled && connected;

    switch (state) {
      case Undocked() when shouldDock:
        await _enterDockMode();
      case Undocked():
        await _relight();
      case Docked(:final savedAudioRouteId) when !shouldDock:
        await _exitDockMode(savedAudioRouteId);
      case Docked():
        break;
    }
  }

  Future<void> _enterDockMode() async {
    final screen = ref.read(screenPowerPortProvider);
    if (screen.isSupported) {
      try {
        await screen.setInternalOn(false);
        _darkPanel = screen;
      } on ScreenPowerException catch (e) {
        Log.app.warning('dock: failed to blank internal screen', e);
      }
    }
    // Disposed meanwhile: onDispose ran before the panel went dark.
    if (!ref.mounted) return _relight();

    String? savedRouteId;
    try {
      await ref.read(audioRoutesProvider.notifier).refresh();
      if (!ref.mounted) return;
      final routes = ref.read(audioRoutesProvider);
      savedRouteId = routes.where((r) => r.isDefault).firstOrNull?.id;
      final externalRoute = routes
          .where((r) => _externalAudioPattern.hasMatch(r.name))
          .firstOrNull;
      if (externalRoute != null && !externalRoute.isDefault) {
        await ref.read(audioRoutesProvider.notifier).setRoute(externalRoute.id);
      }
    } on AudioRouteException catch (e) {
      Log.audio.warning('dock: failed to switch to external audio route', e);
    }

    if (!ref.mounted) return;
    state = Docked(savedAudioRouteId: savedRouteId);
  }

  Future<void> _exitDockMode(String? savedRouteId) async {
    await _relight();
    if (!ref.mounted) return;

    if (savedRouteId != null) {
      try {
        final routes = await ref.read(audioRoutePortProvider).listRoutes();
        if (!ref.mounted) return;
        if (routes.any((r) => r.id == savedRouteId)) {
          await ref.read(audioRoutesProvider.notifier).setRoute(savedRouteId);
        }
      } on AudioRouteException catch (e) {
        Log.audio.warning('dock: failed to restore audio route', e);
      }
    }

    if (!ref.mounted) return;
    state = const Undocked();
  }

  /// Switches the internal panel back on if we switched it off. On failure it
  /// stays recorded, for the next sync or the disposal to try again.
  Future<void> _relight() async {
    final screen = _darkPanel;
    if (screen == null) return;
    try {
      await screen.setInternalOn(true);
      _darkPanel = null;
    } on ScreenPowerException catch (e) {
      Log.app.warning('dock: failed to restore internal screen', e);
    }
  }
}
