// Installed-application sources (Steam, Flatpak, `.desktop`), Riverpod-wrapped.
//
// The only place that knows which backends exist: the catalogue depends on
// the `AppSourcePort` contract, so tests inject fakes and never read the real
// `$HOME`. Adding a platform: one `<os>_…` file per source, one branch below,
// the `Unsupported…` fallback staying last (AGENTS.md §Portabilité).

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/catalog/application/app_source_port.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/desktop_entries.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/flatpak_apps.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/source_environment.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/steam_library.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';

/// One port per source kind. Overridden in tests.
final appSourcePortsProvider = Provider<List<AppSourcePort>>((ref) {
  if (Platform.isLinux) {
    final environment = SourceEnvironment.fromMap(Platform.environment);
    return [
      SteamLibrary(environment),
      FlatpakApps(environment),
      DesktopEntries(environment),
    ];
  }
  return const [
    UnsupportedAppSource(CatalogSourceKind.steam),
    UnsupportedAppSource(CatalogSourceKind.flatpak),
    UnsupportedAppSource(CatalogSourceKind.desktop),
  ];
});
