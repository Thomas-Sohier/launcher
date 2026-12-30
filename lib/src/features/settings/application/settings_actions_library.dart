part of 'settings_actions.dart';

mixin _SettingsActionsLibrary on _SettingsActionsBase {
  /// Hides a tile from the home list. The configuration keeps the entry, so
  /// deleting its id from `hidden_entries` restores the tile.
  Future<void> removeFromList(String nodeId) async {
    final settings = ref.read(settingsProvider);
    if (settings.home.hiddenEntryIds.contains(nodeId)) return;
    await _save(
      settings.copyWith(
        home: settings.home.copyWith(
          hiddenEntryIds: {...settings.home.hiddenEntryIds, nodeId},
          // A tile that leaves the list cannot stay pinned in the favourites
          // row.
          favoriteEntries: [
            for (final id in settings.home.favoriteEntries)
              if (id != nodeId) id,
          ],
        ),
      ),
      _strings.text('Removed from the list'),
    );
  }

  /// Hides the tile [nodeId], or puts it back on the home screen.
  Future<void> toggleHidden(String nodeId) async {
    final settings = ref.read(settingsProvider);
    final hidden = settings.home.hiddenEntryIds;
    if (!hidden.contains(nodeId)) return removeFromList(nodeId);
    await _save(
      settings.copyWith(
        home: settings.home.copyWith(
          hiddenEntryIds: hidden.difference({nodeId}),
        ),
      ),
      _strings.text('Back on the home screen'),
    );
  }

  /// Pins a tile into the favourites row, or unpins it. The favourites row is
  /// built by the catalogue from `favorite_entries`; the tile itself never
  /// leaves its own section.
  Future<void> toggleFavorite(String nodeId) async {
    final settings = ref.read(settingsProvider);
    final favorites = [...settings.home.favoriteEntries];
    final added = !favorites.remove(nodeId);
    if (added) favorites.add(nodeId);
    await _save(
      settings.copyWith(
        home: settings.home.copyWith(favoriteEntries: favorites),
      ),
      _strings.text(added ? 'Added to favourites' : 'Removed from favourites'),
    );
  }

  /// Adds a folder picked in the browser; its games appear once it is scanned.
  Future<void> addGameFolder(String folder) async {
    final settings = ref.read(settingsProvider);
    if (settings.sources.gameFolders.contains(folder)) {
      _fail(_strings.labelled('Folder already added', folder));
      return;
    }
    await _save(
      settings.copyWith(
        sources: settings.sources.copyWith(
          gameFolders: [...settings.sources.gameFolders, folder],
        ),
      ),
      _strings.labelled('Folder added', folder),
    );
  }

  /// Asks before forgetting a game folder: A on its row, or its button.
  void askRemoveGameFolder(String folder) => ref
      .read(modalProvider.notifier)
      .show(RemoveConfirmState(RemoveTarget.gameFolder, folder, name: folder));

  /// Forgets a game folder; the files themselves are left alone.
  Future<void> removeGameFolder(String folder) async {
    final settings = ref.read(settingsProvider);
    await _save(
      settings.copyWith(
        sources: settings.sources.copyWith(
          gameFolders: [
            for (final kept in settings.sources.gameFolders)
              if (kept != folder) kept,
          ],
        ),
      ),
      _strings.labelled('Folder removed', folder),
    );
  }

  /// Adds the file picked in the browser.
  Future<void> addApplication(String path) async {
    final MenuEntry entry;
    try {
      entry = await manualEntry(
        path,
        ref.read(gameLibraryPortProvider),
        icons: ref.read(iconResolverProvider),
      );
    } catch (error) {
      if (ref.mounted) {
        _fail(
          _strings.labelled('Could not add the application', _detail(error)),
        );
      }
      return;
    }
    if (!ref.mounted) return;
    await _addEntry(entry);
  }

  /// Adds an application picked in the list of those installed.
  Future<void> addInstalledApplication(InstalledApplication installed) async {
    final configPath = ref.read(configLoaderProvider).configPath;
    final entry = await installedEntry(
      installed,
      configDir: p.dirname(configPath),
    );
    if (!ref.mounted) return;
    await _addEntry(entry);
  }

  /// Puts [entry] at the end of the first menu section (created when the
  /// configuration has none). Its tile appears at once: the catalogue follows
  /// the configuration.
  Future<void> _addEntry(MenuEntry entry) async {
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

  /// Settings › Applications › an application › a text row: asks for the new
  /// value with the virtual keyboard. The answer goes to the entry [id], and
  /// nowhere if it is gone meanwhile.
  Future<void> editApplicationText(String id, ApplicationRowDef row) async {
    final entry = ref.read(configProvider).value?.entryById(id);
    if (entry == null) return;
    final initial = switch (row.field) {
      ApplicationField.name => entry.title,
      ApplicationField.subtitle => entry.subtitle ?? '',
      ApplicationField.badge => entry.badge ?? '',
      ApplicationField.command => entry.exec,
      ApplicationField.arguments => joinArguments(entry.args),
      _ => null,
    };
    if (initial == null) return;
    final limit = switch (row.field) {
      ApplicationField.name => 48,
      ApplicationField.subtitle => 80,
      ApplicationField.badge => 6,
      _ => null,
    };
    final answer = await ref
        .read(textEntryProvider.notifier)
        .open(
          TextEntryRequest(
            title: _strings.text(row.label),
            initialText: initial,
            // A longer value written by hand stays editable.
            maxLength: limit == null
                ? null
                : math.max(limit, initial.characters.length),
            allowEmpty:
                row.field == ApplicationField.subtitle ||
                row.field == ApplicationField.badge ||
                row.field == ApplicationField.arguments,
          ),
        );
    if (!ref.mounted || answer == null) return;
    final text = row.field == ApplicationField.arguments
        ? answer
        : answer.trim();
    if (text == initial) return;
    final List<String> arguments;
    try {
      arguments = row.field == ApplicationField.arguments
          ? parseArguments(text)
          : const [];
    } on FormatException catch (error) {
      final key = error.message == 'Nothing after the backslash'
          ? 'Nothing after the backslash: nothing was saved'
          : 'Unclosed quote: nothing was saved';
      _fail(_strings.text(key));
      return;
    }
    await changeApplication(
      id,
      (old) => switch (row.field) {
        ApplicationField.name => old.copyWith(title: text),
        ApplicationField.subtitle => old.copyWith(
          subtitle: text,
          clearSubtitle: text.isEmpty,
        ),
        ApplicationField.badge => old.copyWith(
          badge: text,
          clearBadge: text.isEmpty,
        ),
        ApplicationField.command => old.copyWith(exec: text),
        ApplicationField.arguments => old.copyWith(args: arguments),
        _ => old,
      },
    );
  }

  /// Flips the switch [field] of the application [id].
  Future<void> toggleApplication(String id, ApplicationField field) =>
      switch (field) {
        ApplicationField.favorite => toggleFavorite(manualCatalogId(id)),
        ApplicationField.hidden => toggleHidden(manualCatalogId(id)),
        ApplicationField.fullscreen => changeApplication(
          id,
          (e) => e.copyWith(fullscreen: !e.fullscreen),
        ),
        _ => Future.value(),
      };

  /// Saves the value set on [row] of the application [id]; an unchanged value
  /// writes nothing.
  Future<void> saveApplicationEdit(
    String id,
    ApplicationRowDef row,
    int position,
  ) async {
    final editor = row.editor;
    final entry = ref.read(configProvider).value?.entryById(id);
    if (editor == null || entry == null) return;
    if (editor.position(entry) == position) return;
    await changeApplication(id, (e) => editor.write(e, position));
  }

  /// Y on a row: drops the image or the working folder.
  Future<void> clearApplicationValue(String id, ApplicationField field) =>
      changeApplication(
        id,
        (e) => switch (field) {
          ApplicationField.image => e.copyWith(clearIcon: true),
          ApplicationField.workingFolder => e.copyWith(clearCwd: true),
          _ => e,
        },
      );

  /// [updateApplication] with the usual confirmation; nothing when the entry
  /// is gone.
  Future<void> changeApplication(
    String id,
    MenuEntry Function(MenuEntry entry) change,
  ) async {
    final entry = ref.read(configProvider).value?.entryById(id);
    if (entry == null) return;
    await updateApplication(
      id,
      change,
      _strings.labelled('Application updated', change(entry).title),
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
      if (ref.mounted) {
        _fail(
          _strings.labelled('Could not add the application', _detail(error)),
        );
      }
      return;
    }
    if (!ref.mounted) return;
    await updateApplication(
      id,
      (old) => MenuEntry(
        id: id,
        title: fresh.title,
        exec: fresh.exec,
        args: fresh.args,
        cwd: fresh.cwd,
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
              if (entry.id == id) change(entry) else entry,
          ],
        ),
    ],
    confirmation,
  );

  /// Forgets the application [id]; the file itself is left alone.
  Future<void> removeApplication(String id) async {
    // Favourites and hidden tiles hold catalogue node ids; the raw id is what
    // older files may contain.
    final listIds = {manualCatalogId(id), id};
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
              home: settings.home.copyWith(
                favoriteEntries: [
                  for (final favorite in settings.home.favoriteEntries)
                    if (!listIds.contains(favorite)) favorite,
                ],
                hiddenEntryIds: settings.home.hiddenEntryIds.difference(
                  listIds,
                ),
              ),
            ),
          );
      if (ref.mounted) _toast(_strings.labelled('Application removed', title));
    } catch (error) {
      if (ref.mounted) {
        _fail(_strings.labelled('Could not save setting', error));
      }
    }
  }

  /// Steam, Flatpak, `.desktop`, emulation and the game folders, at once.
  Future<void> _rescanLibrary() async {
    try {
      final found = await ref.read(libraryScanProvider.notifier).run();
      if (found == null || !ref.mounted) return;
      _toast(_strings.catalogueRefreshed(found));
    } catch (error) {
      if (ref.mounted) {
        _fail(
          _strings.labelled('Could not scan the game folders', _detail(error)),
        );
      }
    }
  }

  /// Opens the virtual keyboard to set or clear the optional SteamGridDB API
  /// key used by online cover search.
  Future<void> _editSteamGridDbApiKey() async {
    final settings = ref.read(settingsProvider);
    final current = settings.sources.steamGridDbApiKey;
    final answer = await ref
        .read(textEntryProvider.notifier)
        .open(
          TextEntryRequest(
            title: _strings.text('SteamGridDB API key'),
            initialText: current,
            maxLength: 64,
            allowEmpty: true,
          ),
        );
    if (!ref.mounted || answer == null) return;
    final next = answer.trim();
    if (next == current) return;
    await _save(
      settings.copyWith(
        sources: settings.sources.copyWith(steamGridDbApiKey: next),
      ),
      _strings.text(
        next.isEmpty
            ? 'SteamGridDB API key cleared'
            : 'SteamGridDB API key saved',
      ),
    );
  }

  /// Persists a cover image picked via online search for either a manual
  /// `config.toml` entry ([manualEntryId] != null) or an auto-detected game
  /// ([catalogId] stored in `settings.sources.customArtworks`).
  Future<void> setApplicationCover({
    required String catalogId,
    String? manualEntryId,
    required String path,
  }) async {
    if (manualEntryId != null &&
        ref.read(configProvider).value?.entryById(manualEntryId) != null) {
      final settings = ref.read(settingsProvider);
      if (settings.sources.customArtworks.containsKey(catalogId)) {
        final nextMap = Map<String, String>.from(
          settings.sources.customArtworks,
        )..remove(catalogId);
        await _save(
          settings.copyWith(
            sources: settings.sources.copyWith(customArtworks: nextMap),
          ),
          _strings.text('Cover updated'),
        );
      }
      await updateApplication(
        manualEntryId,
        (entry) => entry.copyWith(icon: path),
        _strings.text('Cover updated'),
      );
      return;
    }

    final settings = ref.read(settingsProvider);
    final nextMap = Map<String, String>.from(settings.sources.customArtworks)
      ..[catalogId] = path;
    await _save(
      settings.copyWith(
        sources: settings.sources.copyWith(customArtworks: nextMap),
      ),
      _strings.text('Cover updated'),
    );
  }

  /// Removes a custom cover override for an auto-detected catalogue title.
  Future<void> clearCustomCover(String catalogId) async {
    final settings = ref.read(settingsProvider);
    if (!settings.sources.customArtworks.containsKey(catalogId)) return;
    final nextMap = Map<String, String>.from(settings.sources.customArtworks)
      ..remove(catalogId);
    await _save(
      settings.copyWith(
        sources: settings.sources.copyWith(customArtworks: nextMap),
      ),
      _strings.text('Cover reset'),
    );
  }
}
