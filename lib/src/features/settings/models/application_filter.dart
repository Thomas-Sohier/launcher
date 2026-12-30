// The filters over Settings › Applications.
//
// An entry of `config.toml` has no category: it is told from what it starts.
// An unknown program counts as an application, unless it is a Windows
// executable, a Steam game or a file from a folder of games.

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';

enum ApplicationFilter {
  all('All of them'),
  games('Games'),
  media('Media'),
  apps('Apps');

  const ApplicationFilter(this.label);

  /// AppStrings key.
  final String label;

  bool matches(MenuEntry entry) =>
      this == all || applicationKind(entry) == this;

  bool matchesCatalog(CatalogApplication app) =>
      this == all || catalogApplicationKind(app) == this;
}

const _media = {
  'kodi', 'plex', 'jellyfin', 'vlc', 'mpv', 'spotify', 'youtube', //
  'vacuumtube', 'freetube', 'stremio', 'moonlight', 'nightjar', 'chiaki',
  'netflix', 'twitch', 'tidal', 'deezer', 'celluloid',
};

const _games = {
  'retroarch', 'dolphin', 'ppsspp', 'mgba', 'pcsx2', 'rpcs3', 'cemu', //
  'ryujinx', 'duckstation', 'melonds', 'heroic', 'lutris', 'bottles',
  'steam', 'prismlauncher', 'emudeck', 'es-de', 'itch',
};

final _wordSplit = RegExp(r'[^a-z0-9]+');
final _esDePattern = RegExp(r'(?<![a-z0-9])es-de(?![a-z0-9])');

/// [ApplicationFilter.games], `media` or `apps`.
ApplicationFilter applicationKind(MenuEntry entry) {
  if (findWindowsExecutableArg([entry.exec, ...entry.args]) != null) {
    return ApplicationFilter.games;
  }
  final words = [
    entry.title,
    p.basename(entry.exec),
    ...entry.args,
  ].join(' ').toLowerCase();
  final tokens = words.split(_wordSplit).where((t) => t.isNotEmpty).toSet();
  bool matches(String name) =>
      name == 'es-de' ? _esDePattern.hasMatch(words) : tokens.contains(name);
  if (_media.any(matches)) return ApplicationFilter.media;
  if (_games.any(matches)) return ApplicationFilter.games;
  return p.split(entry.exec).any(_gameFolders.contains)
      ? ApplicationFilter.games
      : ApplicationFilter.apps;
}

/// Classifies an auto-detected [CatalogApplication] into games, media or apps.
ApplicationFilter catalogApplicationKind(CatalogApplication app) {
  final words = '${app.title} ${p.basename(app.launchSpec.executable)}'
      .toLowerCase();
  final tokens = words.split(_wordSplit).where((t) => t.isNotEmpty).toSet();
  bool matches(String name) =>
      name == 'es-de' ? _esDePattern.hasMatch(words) : tokens.contains(name);
  if (_media.any(matches)) return ApplicationFilter.media;
  return switch (app.source.kind) {
    CatalogSourceKind.steam ||
    CatalogSourceKind.pcGame ||
    CatalogSourceKind.emulation => ApplicationFilter.games,
    _ => _games.any(matches) ? ApplicationFilter.games : ApplicationFilter.apps,
  };
}

const _gameFolders = {'Games', 'games', 'Jeux', 'jeux'};
