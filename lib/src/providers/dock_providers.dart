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
class DockState {
  const DockState({
    this.docked = false,
    this.savedAudioRouteId,
    this.internalScreenBlanked = false,
  });

  final bool docked;
  final String? savedAudioRouteId;
  final bool internalScreenBlanked;

  @override
  bool operator ==(Object other) =>
      other is DockState &&
      other.docked == docked &&
      other.savedAudioRouteId == savedAudioRouteId &&
      other.internalScreenBlanked == internalScreenBlanked;

  @override
  int get hashCode =>
      Object.hash(docked, savedAudioRouteId, internalScreenBlanked);

  @override
  String toString() =>
      'DockState(docked: $docked, savedAudioRouteId: $savedAudioRouteId, '
      'internalScreenBlanked: $internalScreenBlanked)';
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
  bool _internalScreenBlanked = false;

  @override
  DockState build() {
    final screen = ref.watch(screenPowerPortProvider);
    ref.onDispose(() {
      if (_internalScreenBlanked && screen.isSupported) {
        _internalScreenBlanked = false;
        unawaited(_restoreInternalScreen(screen));
      }
    });

    ref.listen<bool>(
      externalDisplayConnectedProvider.select((s) => s.value ?? false),
      (_, __) => _scheduleSync(),
      fireImmediately: true,
    );
    ref.listen<bool>(
      settingsProvider.select((s) => s.energy.smartDock),
      (_, __) => _scheduleSync(),
    );

    return const DockState();
  }

  void _scheduleSync() {
    _pending = _pending.then((_) => _sync());
  }

  Future<void> _sync() async {
    if (!ref.mounted) return;
    final enabled = ref.read(settingsProvider).energy.smartDock;
    final connected = ref.read(externalDisplayConnectedProvider).value ?? false;
    final shouldDock = enabled && connected;

    if (shouldDock && !state.docked) {
      await _enterDockMode();
    } else if (!shouldDock && state.docked) {
      await _exitDockMode();
    }
  }

  Future<void> _enterDockMode() async {
    final screen = ref.read(screenPowerPortProvider);
    var blanked = false;
    if (screen.isSupported) {
      try {
        await screen.setInternalOn(false);
        blanked = true;
        _internalScreenBlanked = true;
      } on ScreenPowerException catch (e) {
        Log.app.warning('dock: failed to blank internal screen', e);
      }
    }
    if (!ref.mounted) {
      if (blanked && screen.isSupported) {
        _internalScreenBlanked = false;
        unawaited(_restoreInternalScreen(screen));
      }
      return;
    }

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
    state = DockState(
      docked: true,
      savedAudioRouteId: savedRouteId,
      internalScreenBlanked: blanked,
    );
  }

  Future<void> _exitDockMode() async {
    final savedRouteId = state.savedAudioRouteId;
    final wasBlanked = state.internalScreenBlanked;

    final screen = ref.read(screenPowerPortProvider);
    if (wasBlanked && screen.isSupported) {
      await _restoreInternalScreen(screen);
      _internalScreenBlanked = false;
    }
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
    state = const DockState();
  }

  static Future<void> _restoreInternalScreen(ScreenPowerPort screen) async {
    try {
      await screen.setInternalOn(true);
    } on ScreenPowerException catch (e) {
      Log.app.warning('dock: failed to restore internal screen', e);
    }
  }
}
