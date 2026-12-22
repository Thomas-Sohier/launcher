// Actions métier de l'écran Settings. Le shell ne fait que router l'intention.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/app_sources_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/application/manual_application.dart';
import 'package:switch_launcher/src/features/catalog/models/library_filter.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/application/games_provider.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/profile/models/profile_avatar.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_row_action.dart';
import 'package:switch_launcher/src/features/settings/models/settings_schema.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/app_source_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

final settingsActionsProvider = Provider<SettingsActions>(SettingsActions.new);

/// Exécute les intentions d'une ligne Settings et centralise leurs erreurs.
/// Cette façade est volontairement indépendante du routage du shell.
class SettingsActions {
  SettingsActions(this.ref);
  final Ref ref;

  InputService get _input => ref.read(inputServiceProvider);
  AppStrings get _strings => ref.read(stringsProvider);
  void _toast(String text) => ref.read(toastProvider.notifier).show(text);

  /// A failure: the pill wears the danger colour instead of the accent.
  /// Translated message of a [GameLibraryException], else the raw error.
  Object _detail(Object error) =>
      error is GameLibraryException ? _strings.text(error.message) : error;

  void _fail(String text) => ref.read(toastProvider.notifier).error(text);

  /// Shows an English message, translated when the UI is in French.
  void _say(String english) => _toast(_strings.text(english));

  Future<void> execute(SettingsRowAction action) async {
    switch (action) {
      case SettingsRowAction.reassignGuide:
        if (!_input.canLearn) return _fail(_strings.cannotLearnGuide);
        _input.learnNext();
        ref.read(settingsNavProvider.notifier).setLearning(true);
      case SettingsRowAction.cycleLanguage:
        final settings = ref.read(settingsProvider);
        const choices = ['auto', 'fr', 'en'];
        final index = choices.indexOf(settings.language);
        final language = choices[(index + 1) % choices.length];
        // Confirm in the language just chosen.
        final strings = AppStrings(language);
        await _save(
          settings.copyWith(language: language),
          strings.labelled(
            'Language',
            strings.text(switch (language) {
              'fr' => 'French',
              'en' => 'English',
              _ => 'Automatic',
            }),
          ),
        );
      case SettingsRowAction.cycleAccent:
        final settings = ref.read(settingsProvider);
        final next = nextAccentChoice(settings.accent);
        await _save(
          settings.copyWith(accent: next.color),
          _strings.labelled('Accent colour', _strings.text(next.label)),
        );
      case SettingsRowAction.cycleTileRatio:
        final settings = ref.read(settingsProvider);
        final next = nextTileRatioChoice(settings.tileAspectRatio);
        await _save(
          settings.copyWith(tileAspectRatio: next.ratio),
          _strings.labelled('Tile shape', _strings.text(next.label)),
        );
      case SettingsRowAction.cycleScreenOff:
        final settings = ref.read(settingsProvider);
        final minutes = nextScreenOffChoice(settings.screenOffMinutes);
        await _save(
          settings.copyWith(screenOffMinutes: minutes),
          _strings.labelled('Screen off', screenOffLabel(minutes, _strings)),
        );
      case SettingsRowAction.toggleSoundEffects:
        final settings = ref.read(settingsProvider);
        final enabled = !settings.soundEffects;
        await _save(
          settings.copyWith(soundEffects: enabled),
          _strings.labelled(
            'Sound effects',
            _strings.text(enabled ? 'On' : 'Off'),
          ),
        );
      case SettingsRowAction.cycleSoundVolume:
        final settings = ref.read(settingsProvider);
        final volume = nextVolumeChoice(settings.soundVolume);
        await _save(
          settings.copyWith(soundVolume: volume),
          _strings.labelled('Volume', volumeLabel(volume)),
        );
      case SettingsRowAction.cycleFolderSources:
        await _cycleFolderSources();
      case SettingsRowAction.toggleHomeOrder:
        final settings = ref.read(settingsProvider);
        final order = settings.homeOrder == HomeOrder.recent
            ? HomeOrder.config
            : HomeOrder.recent;
        await _save(
          settings.copyWith(homeOrder: order),
          _strings.labelled('Tile order', homeOrderLabel(order, _strings)),
        );
      case SettingsRowAction.cycleClock:
        final settings = nextClockChoice(ref.read(settingsProvider));
        await _save(
          settings,
          _strings.labelled('Clock', clockLabel(settings, _strings)),
        );
      case SettingsRowAction.toggleDate:
        final settings = ref.read(settingsProvider);
        await _save(
          settings.copyWith(showDate: !settings.showDate),
          _strings.labelled(
            'Date',
            _strings.text(settings.showDate ? 'Off' : 'On'),
          ),
        );
      case SettingsRowAction.toggleNetwork:
        final settings = ref.read(settingsProvider);
        await _save(
          settings.copyWith(showNetwork: !settings.showNetwork),
          _strings.labelled(
            'Network',
            _strings.text(settings.showNetwork ? 'Off' : 'On'),
          ),
        );
      case SettingsRowAction.toggleBattery:
        final settings = ref.read(settingsProvider);
        await _save(
          settings.copyWith(showBattery: !settings.showBattery),
          _strings.labelled(
            'Battery',
            _strings.text(settings.showBattery ? 'Off' : 'On'),
          ),
        );
      case SettingsRowAction.toggleDesktopButton:
        final settings = ref.read(settingsProvider);
        await _save(
          settings.copyWith(showDesktopButton: !settings.showDesktopButton),
          _strings.labelled(
            'Desktop button',
            _strings.text(settings.showDesktopButton ? 'Off' : 'On'),
          ),
        );
      case SettingsRowAction.toggleControllerBattery:
        final settings = ref.read(settingsProvider);
        final shown = !settings.showControllerBattery;
        await _save(
          settings.copyWith(showControllerBattery: shown),
          _strings.labelled(
            'Controller battery',
            _strings.text(shown ? 'On' : 'Off'),
          ),
        );
      case SettingsRowAction.openControllers:
        // Leaving Settings is the shell's business: `SettingsInput` routes this
        // intent instead of running a side effect here.
        break;
      case SettingsRowAction.cycleAvatar:
        final settings = ref.read(settingsProvider);
        final next = nextProfileAvatar(parseProfileAvatar(settings.avatar));
        await _save(
          settings.copyWith(
            avatar: encodeProfileAvatar(next),
            clearAvatar: next is AutomaticAvatar,
          ),
          _strings.labelled('Picture', profileAvatarLabel(next, _strings)),
        );
      case SettingsRowAction.pickAvatarPicture:
        ref.read(filePanelProvider.notifier).pickPicture();
      case SettingsRowAction.manageGameFolders:
        ref.read(filePanelProvider.notifier).show();
      case SettingsRowAction.manageApplications:
        ref.read(filePanelProvider.notifier).show(0, FolderPicker.application);
      case SettingsRowAction.rescanGameFolders:
        await _rescanGameFolders();
      case SettingsRowAction.toggleSteamSource:
        final settings = ref.read(settingsProvider);
        await _toggled(
          'Steam games',
          settings.steamSource,
          settings.copyWith(steamSource: !settings.steamSource),
        );
      case SettingsRowAction.toggleFlatpakSource:
        final settings = ref.read(settingsProvider);
        await _toggled(
          'Flatpak applications',
          settings.flatpakSource,
          settings.copyWith(flatpakSource: !settings.flatpakSource),
        );
      case SettingsRowAction.toggleDesktopSource:
        final settings = ref.read(settingsProvider);
        await _toggled(
          'Desktop entries',
          settings.desktopSource,
          settings.copyWith(desktopSource: !settings.desktopSource),
        );
      case SettingsRowAction.toggleEmulationSource:
        final settings = ref.read(settingsProvider);
        await _toggled(
          'Emulation',
          settings.emulationSource,
          settings.copyWith(emulationSource: !settings.emulationSource),
        );
      case SettingsRowAction.toggleCloseSteam:
        final settings = ref.read(settingsProvider);
        await _toggled(
          'Close Steam after the game',
          settings.closeSteamAfterGame,
          settings.copyWith(closeSteamAfterGame: !settings.closeSteamAfterGame),
        );
      case SettingsRowAction.toggleFsr4Upgrade:
        final settings = ref.read(settingsProvider);
        await _toggled(
          'FSR 4 in Windows games',
          settings.fsr4Upgrade,
          settings.copyWith(fsr4Upgrade: !settings.fsr4Upgrade),
        );
      case SettingsRowAction.refreshAppSources:
        _refreshAppSources();
    }
  }

  Future<void> learned(Binding learned) async {
    if (!ref.read(settingsNavProvider).learning) return;
    await _persistLearned(learned, clearSettingsLearning: true);
  }

  /// Persiste un nouveau bouton Guide appris depuis une autre page que Settings.
  Future<void> learnGuide(Binding learned) =>
      _persistLearned(learned, clearSettingsLearning: false);

  Future<void> _persistLearned(
    Binding learned, {
    required bool clearSettingsLearning,
  }) async {
    final settings = ref.read(settingsProvider);
    final fallback = <Binding>[];
    for (final raw in settings.fallbackBindings) {
      try {
        fallback.add(Binding.decode(raw));
      } catch (error) {
        Log.settings.warning('Skipping malformed fallback: "$raw"', error);
      }
    }
    _input.setBindings([learned, ...fallback]);
    try {
      await ref.read(configProvider.notifier).saveGuideBinding(learned);
      _toast(_strings.labelled('Guide set to', learned.describe()));
    } catch (error) {
      _fail(_strings.labelled('Guide learned but could not be saved', error));
    } finally {
      if (clearSettingsLearning) {
        ref.read(settingsNavProvider.notifier).setLearning(false);
      }
    }
  }

  /// Hides a tile from the home list. The configuration keeps the entry, so
  /// deleting its id from `hidden_entries` restores the tile.
  Future<void> removeFromList(String nodeId) async {
    final settings = ref.read(settingsProvider);
    if (settings.hiddenEntryIds.contains(nodeId)) return;
    await _save(
      settings.copyWith(
        hiddenEntryIds: {...settings.hiddenEntryIds, nodeId},
        // A tile that leaves the list cannot stay pinned in the favourites row.
        favoriteEntries: [
          for (final id in settings.favoriteEntries)
            if (id != nodeId) id,
        ],
      ),
      _strings.text('Removed from the list'),
    );
  }

  /// Pins a tile into the favourites row, or unpins it. The favourites row is
  /// built by the catalogue from `favorite_entries`; the tile itself never
  /// leaves its own section.
  Future<void> toggleFavorite(String nodeId) async {
    final settings = ref.read(settingsProvider);
    final favorites = [...settings.favoriteEntries];
    final added = !favorites.remove(nodeId);
    if (added) favorites.add(nodeId);
    await _save(
      settings.copyWith(favoriteEntries: favorites),
      _strings.text(added ? 'Added to favourites' : 'Removed from favourites'),
    );
  }

  /// Saves the [value] set on the numeric [row]; an unchanged value writes
  /// nothing.
  Future<void> saveStepper(RowDef row, int value) async {
    final stepper = row.stepper;
    final settings = ref.read(settingsProvider);
    if (stepper == null || stepper.read(settings) == value) return;
    await _save(
      stepper.write(settings, value),
      _strings.labelled(row.label, stepper.format(value)),
    );
  }

  /// Adds a folder picked in the browser; its games appear once it is scanned.
  Future<void> addGameFolder(String folder) async {
    final settings = ref.read(settingsProvider);
    if (settings.gameFolders.contains(folder)) {
      _fail(_strings.labelled('Folder already added', folder));
      return;
    }
    await _save(
      settings.copyWith(gameFolders: [...settings.gameFolders, folder]),
      _strings.labelled('Folder added', folder),
    );
  }

  /// Forgets a game folder; the files themselves are left alone.
  Future<void> removeGameFolder(String folder) async {
    final settings = ref.read(settingsProvider);
    await _save(
      settings.copyWith(
        gameFolders: [
          for (final kept in settings.gameFolders)
            if (kept != folder) kept,
        ],
      ),
      _strings.labelled('Folder removed', folder),
    );
  }

  /// Adds the file picked in the browser as an application of the first menu
  /// section (created when the configuration has none). Its tile appears at
  /// once: the catalogue follows the configuration.
  Future<void> addApplication(String path) async {
    final MenuEntry entry;
    try {
      entry = await manualEntry(
        path,
        ref.read(gameLibraryPortProvider),
        icons: ref.read(iconResolverProvider),
      );
    } catch (error) {
      _fail(_strings.labelled('Could not add the application', _detail(error)));
      return;
    }
    if (ref.read(configProvider).value?.entryById(entry.id) != null) {
      _fail(_strings.labelled('Application already added', entry.title));
      return;
    }
    await _saveSections(
      (sections) => [
        if (sections.isEmpty)
          MenuSection(name: 'Apps', entries: [entry])
        else
          MenuSection(
            name: sections.first.name,
            entries: [...sections.first.entries, entry],
          ),
        ...sections.skip(1),
      ],
      _strings.labelled('Application added', entry.title),
    );
  }

  /// Settings › Applications › an application › *File*: starts [path]
  /// instead. Id, image and options are kept; title, command and working
  /// folder follow the new file.
  Future<void> replaceApplicationFile(String id, String path) async {
    final MenuEntry fresh;
    try {
      fresh = await manualEntry(
        path,
        ref.read(gameLibraryPortProvider),
        icons: ref.read(iconResolverProvider),
        id: id,
      );
    } catch (error) {
      _fail(_strings.labelled('Could not add the application', _detail(error)));
      return;
    }
    await updateApplication(
      id,
      (old) => MenuEntry(
        id: id,
        title: fresh.title,
        exec: fresh.exec,
        args: fresh.args,
        cwd: fresh.cwd,
        type: fresh.type,
        icon: old.icon ?? fresh.icon,
        fullscreen: old.fullscreen,
        profile: old.profile,
        guideAction: old.guideAction,
        badge: old.badge,
        subtitle: old.subtitle,
      ),
      _strings.labelled('Application', fresh.title),
    );
  }

  /// Rewrites the application [id] with [change]; [confirmation] is toasted.
  Future<void> updateApplication(
    String id,
    MenuEntry Function(MenuEntry entry) change,
    String confirmation,
  ) => _saveSections(
    (sections) => [
      for (final section in sections)
        MenuSection(
          name: section.name,
          entries: [
            for (final entry in section.entries)
              entry.id == id ? change(entry) : entry,
          ],
        ),
    ],
    confirmation,
  );

  /// Forgets the application [id]; the file itself is left alone.
  Future<void> removeApplication(String id) async {
    // Favourites and hidden tiles hold catalogue node ids; the raw id is what
    // older files may contain.
    final listIds = {'local:$id', id};
    final title = ref.read(configProvider).value?.entryById(id)?.title ?? id;
    try {
      await ref
          .read(configProvider.notifier)
          .saveSections(
            (sections) => [
              for (final section in sections)
                MenuSection(
                  name: section.name,
                  entries: [
                    for (final entry in section.entries)
                      if (entry.id != id) entry,
                  ],
                ),
            ],
            changeSettings: (settings) => settings.copyWith(
              favoriteEntries: [
                for (final favorite in settings.favoriteEntries)
                  if (!listIds.contains(favorite)) favorite,
              ],
              hiddenEntryIds: settings.hiddenEntryIds.difference(listIds),
            ),
          );
      _toast(_strings.labelled('Application removed', title));
    } catch (error) {
      _fail(_strings.labelled('Could not save setting', error));
    }
  }

  /// Stores [picture] as the profile picture, picked in the browser of
  /// Settings › Profile. The path is kept as picked, so a picture under the
  /// config folder stays readable in `config.toml`.
  Future<void> setAvatarPicture(String picture) async {
    final settings = ref.read(settingsProvider);
    await _save(
      settings.copyWith(avatar: picture),
      _strings.labelled('Picture', p.basename(picture)),
    );
  }

  Future<void> _toggled(String label, bool wasOn, Settings next) => _save(
    next,
    _strings.labelled(label, _strings.text(wasOn ? 'Off' : 'On')),
  );

  void _refreshAppSources() {
    for (final kind in installedSourceKinds) {
      ref.invalidate(appSourceTilesProvider(kind));
    }
    _toast(_strings.text('Applications refreshed'));
  }

  Future<void> _rescanGameFolders() async {
    if (ref.read(settingsProvider).gameFolders.isEmpty) {
      _say('Add a game folder first');
      return;
    }
    _say('Scanning game folders…');
    try {
      final games = await ref.refresh(gameExecutablesProvider.future);
      _toast(_strings.gameCount(games.length));
    } catch (error) {
      _fail(_strings.labelled('Could not scan the game folders', error));
    }
  }

  Future<void> _save(Settings settings, String confirmation) async {
    try {
      await ref.read(configProvider.notifier).saveSettings(settings);
      _toast(confirmation);
    } catch (error) {
      _fail(_strings.labelled('Could not save setting', error));
    }
  }

  Future<void> _saveSections(
    List<MenuSection> Function(List<MenuSection> sections) change,
    String confirmation,
  ) async {
    try {
      await ref.read(configProvider.notifier).saveSections(change);
      _toast(confirmation);
    } catch (error) {
      _fail(_strings.labelled('Could not save setting', error));
    }
  }

  Future<void> _cycleFolderSources() async {
    final settings = ref.read(settingsProvider);
    final all = LibraryFilter.folders.map((category) => category.name);
    final grouped = CatalogOrganizer.grouped(settings.folderSources);
    // None, then every source; names this version does not know are kept.
    final unknown = settings.folderSources.where(
      (s) => !CatalogOrganizer.isKnown(s),
    );
    final folderSources = {...unknown, if (grouped.isEmpty) ...all};
    await _save(
      settings.copyWith(folderSources: folderSources),
      _strings.labelled(
        'Folder organisation',
        folderSourcesLabel(folderSources, _strings),
      ),
    );
  }
}
