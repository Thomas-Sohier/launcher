part of 'settings_schema.dart';

final List<CatDef> _libraryCategories = [
  // --- Zone: Games & apps ----------------------------------------------------
  const CatDef(
    SettingsCategoryId.performance,
    'Performance & game profiles',
    LucideIcons.gauge,
    subtitle: 'Unified Global and Per-game screen · same view as Game profile',
    [],
    zone: 'Games & apps',
    embedsGameConfig: true,
  ),
  CatDef(
    SettingsCategoryId.library,
    'Library',
    LucideIcons.gamepad2,
    subtitle:
        'Automatic sources (Steam, Flatpak, emulation) and scanned game folders',
    zone: 'Games & apps',
    [
      const RowDef(
        'Automatic sources',
        id: SettingsRowId.automaticSources,
        isSectionHeading: true,
        divided: false,
      ),
      RowDef(
        'Steam library',
        id: SettingsRowId.steamLibrary,
        description: 'Games installed with Steam',
        toggle: RowToggle(
          read: (s) => s.sources.steam,
          apply: (s, {required on}) =>
              s.copyWith(sources: s.sources.copyWith(steam: on)),
        ),
      ),
      RowDef(
        'Flatpak applications',
        id: SettingsRowId.flatpakApplications,
        description: 'Applications and launchers installed via Flatpak',
        toggle: RowToggle(
          read: (s) => s.sources.flatpak,
          apply: (s, {required on}) =>
              s.copyWith(sources: s.sources.copyWith(flatpak: on)),
        ),
      ),
      RowDef(
        'Emulation & ROMs',
        id: SettingsRowId.emulation,
        description: 'Configured emulators and system folders',
        toggle: RowToggle(
          read: (s) => s.sources.emulation,
          apply: (s, {required on}) =>
              s.copyWith(sources: s.sources.copyWith(emulation: on)),
        ),
      ),
      RowDef(
        'Desktop entries (.desktop)',
        id: SettingsRowId.desktopEntries,
        description: 'Disabled by default · includes Linux system tools',
        toggle: RowToggle(
          read: (s) => s.sources.desktop,
          apply: (s, {required on}) =>
              s.copyWith(sources: s.sources.copyWith(desktop: on)),
        ),
      ),
      const RowDef(
        'Local game folders',
        id: SettingsRowId.localGameFolders,
        isSectionHeading: true,
      ),
      // Drawn as the card listing them.
      RowDef(
        'Game folders',
        id: SettingsRowId.gameFolders,
        value: (v, s, strings) =>
            strings.folderCount(s.sources.gameFolders.length),
        action: SettingsRowAction.manageGameFolders,
        navigates: true,
      ),
      const RowDef(
        'Add a game folder…',
        icon: LucideIcons.folderPlus,
        description:
            'Automatically scans Linux executables, AppImages and .exe files',
        action: SettingsRowAction.addGameFolder,
        navigates: true,
      ),
      const RowDef('Launch and synchronisation', isSectionHeading: true),
      RowDef(
        'Windows executable runner (.exe)',
        description: 'Used to launch Windows games from local folders',
        editor: _runnerEditor,
        unavailable: _noRunner,
      ),
      RowDef(
        'Close Steam after exiting a game',
        description: 'Frees RAM as soon as a Steam title closes',
        toggle: RowToggle(
          read: (s) => s.sources.closeSteamAfterGame,
          apply: (s, {required on}) =>
              s.copyWith(sources: s.sources.copyWith(closeSteamAfterGame: on)),
        ),
        enabledWhen: (s) => s.sources.steam,
      ),
      RowDef(
        'SteamGridDB API key',
        icon: LucideIcons.keyRound,
        description:
            'Optional · unlocks SteamGridDB alongside Steam Store cover search',
        value: (v, s, strings) => s.sources.steamGridDbApiKey.isEmpty
            ? strings.text('Not configured')
            : strings.text('Configured'),
        action: SettingsRowAction.editSteamGridDbApiKey,
        opensKeyboard: true,
      ),
      const RowDef(
        'Refresh the catalogue',
        id: SettingsRowId.refreshCatalogue,
        icon: LucideIcons.refreshCw,
        description: 'Re-indexes Steam, Flatpak, emulation and local folders',
        action: SettingsRowAction.rescanLibrary,
        isCommand: true,
      ),
    ],
  ),
  const CatDef(
    SettingsCategoryId.applications,
    'Applications',
    LucideIcons.appWindow,
    subtitle:
        'Visual list of applications, artwork and individual launch settings',
    [],
    zone: 'Games & apps',
    listsApplications: true,
  ),
];
