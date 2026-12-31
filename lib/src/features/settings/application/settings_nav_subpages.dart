part of 'settings_providers.dart';

mixin _SettingsNavSubPages on _SettingsNavBase {
  /// Opens the sub-page of the added application [id], from its row.
  bool openApplication(String id) {
    if (_entry(id) == null) return false;
    return _open((row) => ApplicationSubPage(id, row));
  }

  /// Opens the sub-page of an auto-detected catalogue application [catalogId].
  bool openCatalogApplication(String catalogId) {
    final exists = ref
        .read(detectedApplicationsProvider)
        .any((a) => a.id == catalogId);
    if (!exists) return false;
    return _open((row) => CatalogApplicationSubPage(catalogId, row));
  }

  /// Opens the Artwork sub-page (Cover & Background image) from an application
  /// or catalogue application sub-page.
  bool openArtwork({
    required ArtworkSearchTarget target,
    required bool canBrowseLocal,
  }) {
    final parent = state.subPage;
    if (_busy || parent == null) return false;
    state = SettingsNavState(
      categoryIndex: state.categoryIndex,
      cursor: ContentCursor(
        0,
        subPage: ArtworkSubPage(
          target: target,
          canBrowseLocal: canBrowseLocal,
          parent: parent,
          returnRow: state.rowIndex ?? 0,
        ),
      ),
    );
    return true;
  }

  /// Opens the performance profile of an auto-detected catalogue application.
  bool openCatalogApplicationProfile(String catalogId) {
    final app = ref
        .read(detectedApplicationsProvider)
        .where((a) => a.id == catalogId)
        .firstOrNull;
    final page = state.subPage;
    if (_busy ||
        app == null ||
        (page != null && page is! CatalogApplicationSubPage)) {
      return false;
    }
    ref.read(gameConfigNavProvider.notifier)
      ..openForGame(app)
      ..enterContent();
    state = SettingsNavState(
      categoryIndex: state.categoryIndex,
      cursor: ContentCursor(
        0,
        subPage: GameConfigSubPage(
          page is CatalogApplicationSubPage
              ? page.returnRow
              : (state.rowIndex ?? 0),
        ),
      ),
    );
    return true;
  }

  /// Opens the list an application is added from.
  bool openAddApplication() => _open(AddApplicationSubPage.new);

  /// Opens the list of game folders, from its row.
  bool openGameFolders() => _open(GameFoldersSubPage.new);

  /// Opens the performance profile of the added application [id], from its row
  /// or from its page.
  bool openApplicationProfile(String id) {
    final entry = _entry(id);
    final page = state.subPage;
    if (_busy ||
        entry == null ||
        (page != null && page is! ApplicationSubPage)) {
      return false;
    }
    final tile = manualCatalogId(id);
    ref.read(gameConfigNavProvider.notifier)
      ..openForGame(
        ref
                .read(catalogApplicationsProvider)
                .where((application) => application.id == tile)
                .firstOrNull ??
            // Hidden from the home: the catalogue leaves it out.
            entry.toCatalogApplication(),
      )
      ..enterContent();
    state = SettingsNavState(
      categoryIndex: state.categoryIndex,
      cursor: ContentCursor(
        0,
        subPage: switch (page) {
          final ApplicationSubPage page => GameConfigSubPage(
            page.returnRow,
            from: page,
          ),
          _ => GameConfigSubPage(state.rowIndex ?? 0),
        },
      ),
    );
    return true;
  }

  /// Puts the cursor on the application [id] of the list, whatever the filter
  /// was.
  void showApplication(String id) {
    final index = _applications.indexWhere((entry) => entry.id == id);
    if (index < 0 || state.subPage != null) return;
    if (!ref.read(applicationFilterProvider).matches(_applications[index])) {
      ref.read(applicationFilterProvider.notifier).show(ApplicationFilter.all);
    }
    moveTo(index + 1);
  }

  /// Opens Profile › Activity statistics.
  bool openActivityStats() => _open(ActivityStatsSubPage.new);

  /// Opens System › Logs.
  bool openLogs() => _open(LogViewerSubPage.new);

  /// Opens System › System health.
  bool openHealth() => _open(HealthSubPage.new);

  /// Opens one of the connection lists, from its row.
  bool openConnections(ConnectionList list) =>
      _open((row) => ConnectionsSubPage(list, row));

  /// The rows of [list] changed: the cursor stays on the same network, device
  /// or tunnel, so A never reaches another one. One that is gone leaves it in
  /// place.
  void followConnections(
    ConnectionList list,
    List<ConnectionEntry> previous,
    List<ConnectionEntry> next,
  ) {
    final row = state.rowIndex;
    final page = state.subPage;
    if (row == null || page is! ConnectionsSubPage || page.list != list) return;
    final key = previous.elementAtOrNull(row)?.key;
    final moved = next.indexWhere((entry) => entry.key == key);
    final target = moved >= 0
        ? moved
        : math.min(row, math.max(0, next.length - 1));
    if (target != row) state = state.onRow(target);
  }

  /// The networks or devices of the Connections page changed: the cursor stays
  /// on the same one, even when it becomes the network in use. One that is gone
  /// leaves it on a neighbour.
  void followHub(ConnectionsHub previous, ConnectionsHub next) {
    final row = state.rowIndex;
    if (row == null || state.subPage != null) return;
    final slot = state.row?.slot;
    if (slot == null) return;
    final held = previous[slot];
    final target = held == null ? null : _slotRow(next, held);
    if (target == null) return _leaveMissingRow();
    if (target != row) state = state.onRow(target);
  }

  /// The row of the category where [entry] is laid out.
  int? _slotRow(ConnectionsHub hub, ConnectionEntry entry) {
    for (final (index, row) in state.category.rows.indexed) {
      final slot = row.slot;
      if (slot == null) continue;
      final held = hub[slot];
      if (held.runtimeType == entry.runtimeType && held?.key == entry.key) {
        return index;
      }
    }
    return null;
  }

  /// Opens the page of the saved network [ssid], from the list or from the
  /// Connections page.
  bool openWifiNetwork(String ssid) {
    final row = state.rowIndex;
    if (_busy || row == null) return false;
    final page = switch (state.subPage) {
      final ConnectionsSubPage list => WifiNetworkSubPage(ssid, list),
      null => WifiNetworkSubPage.fromHub(ssid, row),
      _ => null,
    };
    if (page == null) return false;
    ref.read(wifiHelpOpenProvider.notifier).close();
    state = SettingsNavState(
      categoryIndex: state.categoryIndex,
      cursor: ContentCursor(0, subPage: page),
    );
    return true;
  }

  /// The page of [ssid] changed: the cursor stays on the same row. A network
  /// that is forgotten or out of range takes its page with it.
  void followWifiPage(String ssid, WifiPage? previous, WifiPage? next) {
    final row = state.rowIndex;
    final page = state.subPage;
    if (row == null || page is! WifiNetworkSubPage || page.ssid != ssid) return;
    if (next == null) {
      dismissPrompt();
      closeSubPage();
      return;
    }
    final item = previous?.items.elementAtOrNull(row);
    final moved = item == null ? -1 : next.items.indexOf(item);
    final target = moved >= 0 ? moved : math.min(row, next.items.length - 1);
    if (target != row) state = state.onRow(target);
  }

  /// Opens the declarative sub-menu belonging to the focused row.
  bool openSubMenu() {
    final parent = state.row;
    if (parent == null || !parent.isSubMenu) return false;
    final subRows = _subMenuRowsOf(parent);
    return _open(
      SubMenuSubPage.new,
      cursorOn: subRows.isEmpty ? 0 : subRows.first,
    );
  }

  /// Opens a sub-page from the focused row of a category, or from its sidebar
  /// entry.
  bool _open(SettingsSubPage Function(int returnRow) page, {int cursorOn = 0}) {
    if (_busy || state.subPage != null) return false;
    state = SettingsNavState(
      categoryIndex: state.categoryIndex,
      cursor: ContentCursor(cursorOn, subPage: page(state.rowIndex ?? 0)),
    );
    return true;
  }

  /// Back to the category, or to the list of networks from one of them, cursor
  /// on the row the sub-page was opened from.
  bool closeSubPage() {
    final page = state.subPage;
    if (page == null) return false;
    if (page case ArtworkSubPage(:final parent, :final returnRow)) {
      state = SettingsNavState(
        categoryIndex: state.categoryIndex,
        cursor: ContentCursor(returnRow, subPage: parent),
      );
      return true;
    }
    if (page case WifiNetworkSubPage(:final list?)) {
      final row = ref
          .read(connectionEntriesProvider(list.list))
          .indexWhere((entry) => entry.key == page.ssid);
      state = SettingsNavState(
        categoryIndex: state.categoryIndex,
        cursor: ContentCursor(math.max(0, row), subPage: list),
      );
      return true;
    }
    if (page is GameConfigSubPage && !state.category.embedsGameConfig) {
      // The next one opened from Settings starts from the global profile.
      ref.read(gameConfigNavProvider.notifier).openGlobal();
      if (page.from case final from? when _entry(from.id) != null) {
        state = SettingsNavState(
          categoryIndex: state.categoryIndex,
          cursor: ContentCursor(
            ApplicationField.performance.index,
            subPage: from,
          ),
        );
        return true;
      }
    }
    final rows = _rowsOf(state.category);
    // The network may have moved on the page meanwhile, or be gone.
    final returnRow = switch (page) {
      WifiNetworkSubPage(:final ssid) =>
        _slotRow(
              ref.read(connectionsHubProvider),
              WifiEntry(WifiNetwork(ssid: ssid)),
            ) ??
            page.returnRow,
      _ => page.returnRow,
    };
    final closed = SettingsNavState(categoryIndex: state.categoryIndex);
    state = rows.isEmpty
        ? closed
        : closed.onRow(
            rows.lastWhere((i) => i <= returnRow, orElse: () => rows.first),
          );
    // An edited application may have left the filter.
    _leaveMissingRow();
    return true;
  }
}
