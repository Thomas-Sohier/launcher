// The filters over Settings › Applications.
//
// An entry of `config.toml` has no category: it is told from what it starts.
// An unknown program counts as an application, unless it is a Windows
// executable, a Steam game or a file from a folder of games.

import 'package:switch_launcher/src/config/config_model.dart';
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
}

const _media = [
  'kodi', 'plex', 'jellyfin', 'vlc', 'mpv', 'spotify', 'youtube', //
  'vacuumtube', 'freetube', 'stremio', 'moonlight', 'nightjar', 'chiaki',
  'netflix', 'twitch', 'tidal', 'deezer', 'celluloid',
];

const _games = [
  'retroarch', 'dolphin', 'ppsspp', 'mgba', 'pcsx2', 'rpcs3', 'cemu', //
  'ryujinx', 'duckstation', 'melonds', 'heroic', 'lutris', 'bottles',
  'steam', 'prismlauncher', 'emudeck', 'es-de', 'itch',
];

/// [ApplicationFilter.games], `media` or `apps`.
ApplicationFilter applicationKind(MenuEntry entry) {
  if (findWindowsExecutableArg([entry.exec, ...entry.args]) != null) {
    return ApplicationFilter.games;
  }
  final words = [
    entry.title,
    entry.exec.split('/').last,
    ...entry.args,
  ].join(' ').toLowerCase();
  if (_media.any(words.contains)) return ApplicationFilter.media;
  if (_games.any(words.contains)) return ApplicationFilter.games;
  return entry.exec.split('/').any((part) => _gameFolders.contains(part))
      ? ApplicationFilter.games
      : ApplicationFilter.apps;
}

const _gameFolders = {'Games', 'games', 'Jeux', 'jeux'};
