// Réglages rapides, Riverpod. Seul fichier qui choisit le backend ; les
// tests injectent un port factice et ne touchent jamais au bus.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_audio/launcher_audio.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:switch_launcher/src/features/audio/application/audio_route_volume_store.dart';
import 'package:switch_launcher/src/features/quick_menu/application/dbus_quick_settings_sources.dart';
import 'package:switch_launcher/src/features/quick_menu/application/linux_quick_settings.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_levels_store.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';
import 'package:switch_launcher/src/providers/dbus_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

QuickSettingsPort platformQuickSettings({DBusHub? hub}) {
  if (Platform.isLinux) {
    return LinuxQuickSettings(
      steamos: DBusSteamOsManager(hub: hub),
      cpu: DBusPowerStationCpu(hub: hub),
      logind: DBusLogindBrightness(hub: hub),
    );
  }
  return const UnsupportedQuickSettings();
}

/// Fabrique du backend par défaut ; `test/flutter_test_config.dart` la remplace.
QuickSettingsPort Function() createQuickSettingsPort = platformQuickSettings;

/// Attentes du menu rapide ; les tests la remplacent.
final quickDelayProvider = Provider<Delay>((_) => Future<void>.delayed);

final quickSettingsPortProvider = Provider<QuickSettingsPort>((ref) {
  final port = identical(createQuickSettingsPort, platformQuickSettings)
      ? platformQuickSettings(hub: ref.watch(dbusHubProvider))
      : createQuickSettingsPort();
  ref.onDispose(port.dispose);
  return port;
});

final quickLevelsStoreProvider = Provider<QuickLevelsStore>(
  (_) => QuickLevelsStore.createDefault(),
);

/// Restores the player's last saved brightness and volume on startup.
/// Alive for the whole session, read once by the shell.
final quickLevelsKeeperProvider = Provider<QuickLevelsKeeper>((ref) {
  final keeper = QuickLevelsKeeper(
    port: ref.watch(quickSettingsPortProvider),
    store: ref.watch(quickLevelsStoreProvider),
    routeVolumeStore: ref.watch(audioRouteVolumeStoreProvider),
    activeRouteKind: () => ref
        .read(audioRoutesProvider)
        .where((r) => r.isDefault)
        .firstOrNull
        ?.kind,
    delay: ref.watch(quickDelayProvider),
  );
  ref.onDispose(keeper.dispose);
  return keeper;
});

/// Re-applies saved brightness and volume across reboots (with short retries
/// for cold-boot PipeWire / logind readiness) without ever overriding a manual
/// adjustment made after startup.
class QuickLevelsKeeper {
  QuickLevelsKeeper({
    required QuickSettingsPort port,
    required QuickLevelsStore store,
    AudioRouteVolumeStore? routeVolumeStore,
    AudioRouteKind? Function()? activeRouteKind,
    Delay delay = Future<void>.delayed,
    this.retryDelays = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
    ],
  }) : _port = port,
       _store = store,
       _routeVolumeStore = routeVolumeStore,
       _activeRouteKind = activeRouteKind,
       _delay = delay {
    unawaited(apply());
  }

  final QuickSettingsPort _port;
  final QuickLevelsStore _store;
  final AudioRouteVolumeStore? _routeVolumeStore;
  final AudioRouteKind? Function()? _activeRouteKind;
  final Delay _delay;
  final List<Duration> retryDelays;

  bool _disposed = false;
  bool _brightnessTouched = false;
  bool _volumeTouched = false;
  Future<void> _writes = Future.value();

  void markBrightnessTouched() => _brightnessTouched = true;
  void markVolumeTouched() => _volumeTouched = true;

  /// Persists [brightness] (`0..1`) to [QuickLevelsStore], serialized so
  /// brightness and volume writes never clobber each other.
  Future<void> rememberBrightness(double brightness) {
    _brightnessTouched = true;
    return _remember((current) => current.copyWith(brightness: brightness));
  }

  /// Persists [volume] (`0..1`) to [QuickLevelsStore], and to
  /// [AudioRouteVolumeStore] for the currently active route kind when known.
  Future<void> rememberVolume(double volume) {
    _volumeTouched = true;
    final kind = _activeRouteKind?.call();
    return _remember(
      (current) => current.copyWith(volume: volume),
      routeKind: kind,
      routeVolume: volume,
    );
  }

  Future<void> _remember(
    QuickLevels Function(QuickLevels) update, {
    AudioRouteKind? routeKind,
    double? routeVolume,
  }) {
    final write = _writes.then((_) async {
      try {
        await _store.write(update(await _store.read()));
      } on StoreException catch (e) {
        Log.quickMenu.warning('quick levels not saved', e);
      }
      final routeStore = _routeVolumeStore;
      if (routeStore != null && routeKind != null && routeVolume != null) {
        try {
          final current = await routeStore.read();
          await routeStore.write({
            ...current,
            routeKind.name: routeVolume.clamp(0.0, 1.0),
          });
        } on StoreException catch (e) {
          Log.audio.warning('audio route volume not saved', e);
        }
      }
    });
    _writes = write.then((_) {}, onError: (_) {});
    return write;
  }

  Future<void> apply() async {
    final saved = await _store.read();
    if (_disposed || saved.isEmpty) return;
    await Future.wait([
      if (saved.brightness case final b?)
        _applyWithRetry(
          label: 'brightness',
          touched: () => _brightnessTouched,
          write: () => _port.setBrightness(b),
        ),
      if (saved.volume case final v?)
        _applyWithRetry(
          label: 'volume',
          touched: () => _volumeTouched,
          write: () => _port.setVolume(v),
        ),
    ]);
  }

  Future<void> _applyWithRetry({
    required String label,
    required bool Function() touched,
    required Future<void> Function() write,
  }) async {
    for (var attempt = 0; attempt <= retryDelays.length; attempt++) {
      if (_disposed || touched()) return;
      try {
        await write();
        Log.quickMenu.info('restored $label on startup');
        return;
      } on QuickSettingsException catch (e) {
        if (attempt >= retryDelays.length || _disposed || touched()) {
          Log.quickMenu.warning('$label not restored on startup: $e');
          return;
        }
        await _delay(retryDelays[attempt]);
      } on Object catch (e) {
        Log.quickMenu.warning('$label not restored on startup', e);
        return;
      }
    }
  }

  void dispose() {
    _disposed = true;
  }
}
