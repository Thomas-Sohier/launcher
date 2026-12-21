// Flatpak applications, read from the `.desktop` files Flatpak exports (no
// `flatpak` process, no daemon): `/var/lib/flatpak/exports/share/applications`
// and `~/.local/share/flatpak/exports/share/applications`. Started with
// `flatpak run <appid>`; the appid is the exported file's name.

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/catalog/application/sources/desktop_entries.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/desktop_entry.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';

class FlatpakApps extends DesktopFileSource {
  FlatpakApps(super.environment);

  /// The Steam client is not a game: Steam titles come from `SteamLibrary`.
  static const _steam = 'com.valvesoftware.Steam';

  @override
  CatalogSourceKind get kind => CatalogSourceKind.flatpak;

  @override
  List<String> get directories => [
    for (final dir in environment.flatpakExports) p.join(dir, 'applications'),
  ];

  @override
  String sourceIdFor(String fileId) =>
      fileId.substring(0, fileId.length - '.desktop'.length);

  @override
  bool accepts(String fileId, DesktopEntry entry) =>
      sourceIdFor(fileId) != _steam;

  @override
  ApplicationLaunchSpec launchSpecFor(String fileId, DesktopEntry entry) =>
      ApplicationLaunchSpec(
        executable: 'flatpak',
        arguments: ['run', sourceIdFor(fileId)],
      );
}
