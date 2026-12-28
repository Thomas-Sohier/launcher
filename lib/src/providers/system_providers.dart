// What the About page reports about the machine, Riverpod-wrapped.
//
// This is the *only* place that knows which system backends exist, mirroring
// `networkPortProvider`. The page depends on [SystemInfo] alone; adding a
// target is `<os>_system_info.dart` plus one branch below, and its test.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_hardware/launcher_hardware.dart' as hw;
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/application/app_sources_provider.dart';
import 'package:switch_launcher/src/features/games/application/games_provider.dart';
import 'package:switch_launcher/src/features/system/application/config_backup_service.dart';
import 'package:switch_launcher/src/features/system/application/linux_mount_watcher.dart';
import 'package:switch_launcher/src/features/system/application/linux_system_info.dart';
import 'package:switch_launcher/src/features/system/application/mount_watcher_port.dart';
import 'package:switch_launcher/src/features/system/application/system_info_port.dart';
import 'package:switch_launcher/src/features/system/models/system_info.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/state_root.dart';

SystemInfoPort platformSystemInfo() {
  if (Platform.isLinux) return LinuxSystemInfo();
  // Windows and macOS backends are still to be written: the page keeps its
  // version, display and network rows.
  return const UnsupportedSystemInfo();
}

MountWatcherPort platformMountWatcher() {
  if (Platform.isLinux) return LinuxMountWatcher();
  return const UnsupportedMountWatcher();
}

hw.StoragePort platformStorage() {
  if (Platform.isLinux) return hw.LinuxStorage();
  return const hw.UnsupportedStorage();
}

/// Factory of the default backend. `test/flutter_test_config.dart` swaps it so
/// no test reads the developer's `/proc` or runs `df`.
SystemInfoPort Function() createSystemInfoPort = platformSystemInfo;

/// Factory of the default mount watcher; swapped in `test/flutter_test_config.dart`.
MountWatcherPort Function() createMountWatcherPort = platformMountWatcher;

/// Factory of the default storage backend; swapped in `test/flutter_test_config.dart`.
hw.StoragePort Function() createStoragePort = platformStorage;

final systemInfoPortProvider = Provider<SystemInfoPort>(
  (_) => createSystemInfoPort(),
);

final mountWatcherPortProvider = Provider<MountWatcherPort>(
  (_) => createMountWatcherPort(),
);

final storagePortProvider = Provider<hw.StoragePort>((ref) {
  final port = createStoragePort();
  ref.onDispose(port.dispose);
  return port;
});

/// One reading per session: the About page is not a system monitor. A backend
/// that fails resolves to the empty reading, never to an error the page would
/// have to special-case.
final systemInfoProvider = FutureProvider<SystemInfo>(
  (ref) => ref.watch(systemInfoPortProvider).read(),
);

/// Mounted real storage volumes detected by [storagePortProvider].
final storageVolumesProvider = FutureProvider<List<hw.StorageVolume>>(
  (ref) => ref.watch(storagePortProvider).listVolumes(),
);

/// Allow-listed JSON backup/restore service for launcher config and state.
final configBackupServiceProvider = Provider<ConfigBackupService>((ref) {
  final configDir = p.dirname(ref.watch(configLoaderProvider).configPath);
  final stateDir = launcherStateRoot(Platform.environment);
  return ConfigBackupService(configDir: configDir, stateDir: stateDir);
});

/// Refreshes disk readings and removable-media catalogues (Steam, emulation,
/// local folders) whenever a mount appears or disappears. Mounted from
/// `_ShellHost` via `ref.listen`.
final mountRescanProvider = Provider<void>((ref) {
  final watcher = ref.watch(mountWatcherPortProvider);
  final sub = watcher.watchChanges().listen((_) {
    Log.catalog.info('storage mount changed: refreshing library and disk info');
    ref
      ..invalidate(systemInfoProvider)
      ..invalidate(storageVolumesProvider)
      ..invalidate(appSourceTilesProvider(CatalogSourceKind.steam))
      ..invalidate(appSourceTilesProvider(CatalogSourceKind.emulation))
      ..invalidate(gameExecutablesProvider);
  });
  ref.onDispose(sub.cancel);
});
