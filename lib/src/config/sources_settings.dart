import 'package:switch_launcher/src/config/config_value.dart';

/// Where the games and applications come from (Settings › Library).
class SourcesSettings extends ConfigValue {
  const SourcesSettings({
    List<String> gameFolders = const [],
    this.exeRunner = '',
    this.steam = true,
    this.flatpak = true,
    this.desktop = false,
    this.emulation = true,
    this.closeSteamAfterGame = true,
    this.steamGridDbApiKey = '',
    Map<String, String> customArtworks = const {},
  }) : _gameFolders = gameFolders,
       _customArtworks = customArtworks;

  /// Folders picked in Settings → Games. Every game executable found below
  /// them gets a tile; the order is the order they were added.
  final List<String> _gameFolders;
  List<String> get gameFolders => List.unmodifiable(_gameFolders);

  /// What runs a Windows executable on Linux (`wine`, `umu-run`…). Empty:
  /// `.exe` files are not games there. Ignored on other platforms.
  final String exeRunner;

  /// Installed-application sources shown in the catalogue (`source_steam`,
  /// `source_flatpak`, `source_desktop`, `source_emulation`). `.desktop`
  /// entries are off by default: a desktop install lists dozens of system
  /// tools.
  final bool steam;
  final bool flatpak;
  final bool desktop;
  final bool emulation;

  /// Quit the Steam client once the game it started has exited
  /// (`close_steam_after_game`). Steam is only ever started on demand.
  final bool closeSteamAfterGame;

  /// Optional SteamGridDB API key (`steamgriddb_api_key`) for online cover
  /// search alongside the keyless Steam Store provider.
  final String steamGridDbApiKey;

  /// Custom cover image paths keyed by catalogue node id (`custom_artworks`),
  /// letting auto-detected games (Steam, Flatpak, emulation, local folders)
  /// keep covers chosen through the online artwork search.
  final Map<String, String> _customArtworks;
  Map<String, String> get customArtworks => Map.unmodifiable(_customArtworks);

  factory SourcesSettings.fromMap(Map<String, dynamic> m) => SourcesSettings(
    gameFolders: List<String>.unmodifiable(
      (m['game_folders'] as List? ?? const [])
          .map((value) => '$value'.trim())
          .where((folder) => folder.isNotEmpty)
          .toSet(),
    ),
    exeRunner: switch (m['exe_runner']) {
      final String runner => runner.trim(),
      _ => '',
    },
    steam: (m['source_steam'] as bool?) ?? true,
    flatpak: (m['source_flatpak'] as bool?) ?? true,
    desktop: (m['source_desktop'] as bool?) ?? false,
    emulation: (m['source_emulation'] as bool?) ?? true,
    closeSteamAfterGame: (m['close_steam_after_game'] as bool?) ?? true,
    steamGridDbApiKey: switch (m['steamgriddb_api_key']) {
      final String key => key.trim(),
      _ => '',
    },
    customArtworks: switch (m['custom_artworks']) {
      final Map<dynamic, dynamic> raw => Map<String, String>.unmodifiable({
        for (final entry in raw.entries)
          if ('${entry.key}'.trim().isNotEmpty &&
              '${entry.value}'.trim().isNotEmpty)
            '${entry.key}'.trim(): '${entry.value}'.trim(),
      }),
      _ => const {},
    },
  );

  SourcesSettings copyWith({
    List<String>? gameFolders,
    String? exeRunner,
    bool? steam,
    bool? flatpak,
    bool? desktop,
    bool? emulation,
    bool? closeSteamAfterGame,
    String? steamGridDbApiKey,
    Map<String, String>? customArtworks,
  }) => SourcesSettings(
    gameFolders: gameFolders ?? this.gameFolders,
    exeRunner: exeRunner ?? this.exeRunner,
    steam: steam ?? this.steam,
    flatpak: flatpak ?? this.flatpak,
    desktop: desktop ?? this.desktop,
    emulation: emulation ?? this.emulation,
    closeSteamAfterGame: closeSteamAfterGame ?? this.closeSteamAfterGame,
    steamGridDbApiKey: steamGridDbApiKey ?? this.steamGridDbApiKey,
    customArtworks: customArtworks ?? this.customArtworks,
  );

  @override
  List<Object?> get values => [
    _gameFolders,
    exeRunner,
    steam,
    flatpak,
    desktop,
    emulation,
    closeSteamAfterGame,
    steamGridDbApiKey,
    _customArtworks,
  ];
}
