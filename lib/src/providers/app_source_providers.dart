// Installed-application sources (Steam, Flatpak, `.desktop`, emulation), Riverpod-wrapped.
//
// The only place that knows which backends exist: the catalogue depends on
// the `AppSourcePort` contract, so tests inject fakes and never read the real
// `$HOME`. Adding a platform: one `<os>_…` file per source, one branch below,
// the `Unsupported…` fallback staying last (AGENTS.md §Portabilité).

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/application/app_source_port.dart';
import 'package:switch_launcher/src/features/catalog/application/manual_application.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/desktop_entries.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/desktop_entry.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/emulator_library.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/flatpak_apps.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/source_environment.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/steam_library.dart';
import 'package:switch_launcher/src/shared/assets/cache_root.dart';

/// Real sources of this platform. Replaced in tests by
/// `test/flutter_test_config.dart`, so no test reads the developer's `$HOME`.
List<AppSourcePort> Function() createAppSourcePorts = platformAppSources;

/// Installed-application backends of the running platform.
List<AppSourcePort> platformAppSources() {
  if (Platform.isLinux) {
    final environment = SourceEnvironment.fromMap(Platform.environment);
    final emulationArtworkCache = p.join(
      launcherCacheRoot(Platform.environment),
      'apps',
      'artwork',
      CatalogSourceKind.emulation.name,
    );
    return [
      SteamLibrary(environment),
      FlatpakApps(environment),
      DesktopEntries(environment),
      EmulatorLibrary(
        environment,
        download: httpCoverDownload,
        artworkCache: emulationArtworkCache,
      ),
    ];
  }
  return unsupportedAppSources();
}

/// Where the icon of a `.desktop` picked by hand is looked up.
final iconResolverProvider = Provider<IconResolver>(
  (_) => IconResolver(
    Platform.isLinux
        ? SourceEnvironment.fromMap(Platform.environment).iconDataDirs
        : const [],
  ),
);

/// Environment used for automatic freedesktop `.desktop` icon lookup on manual
/// applications. Replaced in tests by `test/flutter_test_config.dart` so no
/// test reads the developer's `/usr/share/applications`.
SourceEnvironment? Function() createAutomaticIconEnvironment = () =>
    Platform.isLinux ? SourceEnvironment.fromMap(Platform.environment) : null;

/// Cached automatic `.desktop` icon resolver for manual applications.
final automaticAppIconResolverProvider = Provider<AutomaticAppIconResolver>(
  (_) =>
      AutomaticAppIconResolver(environment: createAutomaticIconEnvironment()),
);

/// Resolves a freedesktop `.desktop` icon path asynchronously for [executable],
/// cached inside [automaticAppIconResolverProvider].
final automaticAppIconProvider = FutureProvider.family<String?, String>(
  (ref, executable) =>
      ref.watch(automaticAppIconResolverProvider).resolve(executable),
);

/// Every source kind, each one empty.
List<AppSourcePort> unsupportedAppSources() => const [
  UnsupportedAppSource(CatalogSourceKind.steam),
  UnsupportedAppSource(CatalogSourceKind.flatpak),
  UnsupportedAppSource(CatalogSourceKind.desktop),
  UnsupportedAppSource(CatalogSourceKind.emulation),
];

/// One port per source kind. Overridden in tests.
final appSourcePortsProvider = Provider<List<AppSourcePort>>(
  (ref) => createAppSourcePorts(),
);
