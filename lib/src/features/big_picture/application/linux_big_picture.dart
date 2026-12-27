// Steam Big Picture on Linux: found when `steam` is on the PATH and an account
// signed in on this machine (`config/loginusers.vdf`). Nothing starts Steam
// here.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/big_picture/application/big_picture_port.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/source_environment.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/steam_library.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/shared/vdf/vdf.dart';

class LinuxBigPicture implements BigPicturePort {
  const LinuxBigPicture(this.environment);

  final SourceEnvironment environment;

  static const _steam = 'steam';

  static const _application = CatalogApplicationAdapter(
    namespace: 'steam-client',
    sourceId: 'big-picture',
    title: 'Steam',
    launchSpec: ApplicationLaunchSpec(
      executable: _steam,
      // The option for a client that starts, the URL for one already running.
      arguments: ['-gamepadui', 'steam://open/bigpicture'],
      // Never frozen: its downloads and the games it starts go on.
      profile: AppProfile.background,
      guideAction: GuideAction.openMenu,
      steamClient: true,
    ),
  );

  @override
  Future<CatalogApplication?> application() async =>
      await _installed() && await _signedIn() ? _application : null;

  Future<bool> _installed() async {
    for (final dir in environment.executableDirs) {
      if (await File(p.join(dir, _steam)).exists()) return true;
    }
    return false;
  }

  Future<bool> _signedIn() async {
    for (final root in SteamLibrary.rootsOf(environment)) {
      try {
        final text = await File(
          p.join(root, 'config', 'loginusers.vdf'),
        ).readAsString();
        if (vdfMap(parseVdf(text), 'users')?.isNotEmpty ?? false) return true;
      } on FileSystemException {
        // No account file there.
      } on FormatException {
        // Damaged: no account can be read from it.
      }
    }
    return false;
  }
}
