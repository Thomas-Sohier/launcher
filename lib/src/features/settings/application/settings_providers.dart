// UI state layer — Riverpod notifiers replacing the old ChangeNotifiers.
//
// Pure, synchronous view state: home-grid focus, settings-screen navigation,
// pause overlay selection and the transient toast. Each holds an immutable
// snapshot and exposes intent methods the shell/input router invoke; widgets
// watch the derived providers. No I/O, no Sway, no FFI here.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/installed_applications.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/energy/application/energy_log.dart';
import 'package:switch_launcher/src/features/energy/models/energy_forecast.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/application/games_provider.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/features/profile/application/activity_stats_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/machine_readings.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/models/wifi_band_state.dart';
import 'package:switch_launcher/src/features/system/models/system_info.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_provider.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/bluetooth_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/desktop_mode_providers.dart';
import 'package:switch_launcher/src/providers/diagnostics_providers.dart';
import 'package:switch_launcher/src/providers/dock_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/led_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/providers/panel_saving_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/rumble_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/providers/system_providers.dart';
import 'package:switch_launcher/src/providers/update_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/navigation/kept_place.dart';

// --- Settings-screen navigation ---------------------------------------------

/// The filter over the list of applications; it lasts until Settings opens
/// again.
final applicationFilterProvider =
    NotifierProvider<ApplicationFilterNotifier, ApplicationFilter>(
      ApplicationFilterNotifier.new,
    );

class ApplicationFilterNotifier extends Notifier<ApplicationFilter> {
  @override
  ApplicationFilter build() => ApplicationFilter.all;

  void show(ApplicationFilter filter) => state = filter;

  void next() => state = ApplicationFilter
      .values[(state.index + 1) % ApplicationFilter.values.length];
}

final settingsNavProvider =
    NotifierProvider<SettingsNavNotifier, SettingsNavState>(
      SettingsNavNotifier.new,
    );

class SettingsNavNotifier extends Notifier<SettingsNavState> {
  @override
  SettingsNavState build() {
    listenSelf((_, next) {
      if (next.subPage is GameConfigSubPage || next.category.embedsGameConfig) {
        ref.read(gameConfigNavProvider.notifier).prepare();
      }
    });
    // Entries and folders can go away under the cursor (removal, reload from
    // disk): the pages follow the configuration.
    ref.listen(configProvider, (_, next) => _reconcile(next.value));
    // Capabilities can resolve or change after entering Settings; keep the
    // cursor on a visible category and row.
    ref.listen(machineCapabilitiesProvider, (_, _) => _reconcileCapabilities());
    // The cursor only walks the applications shown.
    ref.listen(applicationFilterProvider, (_, _) => _leaveMissingRow());
    return const SettingsNavState();
  }

  void enter() {
    ref.invalidate(machineCapabilitiesProvider);
    ref.read(applicationFilterProvider.notifier).show(ApplicationFilter.all);
    // The desktop may have changed it.
    unawaited(ref.read(chargeLimitProvider.notifier).refresh());
    unawaited(_loadMachineValues());
    _lastRows.clear();
    final visible = _visibleCategoryIndexes();
    state = SettingsNavState(
      categoryIndex: visible.isEmpty ? 0 : visible.first,
    );
  }

  /// Levels, audio outputs and switches: read from the machine, which the quick
  /// menu or the desktop may have changed.
  Future<void> _loadMachineValues() =>
      ref.read(machineReadingsProvider.notifier).read({
        MachineReading.levels,
        MachineReading.audioRoutes,
        MachineReading.toggles,
        MachineReading.padSensors,
        MachineReading.display,
      });

  MenuEntry? _entry(String id) => ref.read(configProvider).value?.entryById(id);

  List<MenuEntry> get _applications =>
      ref.read(configProvider).value?.allEntries ?? const [];

  MachineCapabilities get _capabilities =>
      ref.read(machineCapabilitiesProvider);

  List<int> _visibleCategoryIndexes() {
    final capabilities = _capabilities;
    return [
      for (var i = 0; i < kSettingsSchema.length; i++)
        if (kSettingsSchema[i].isShown(capabilities)) i,
    ];
  }

  void _reconcileCapabilities() {
    final visible = _visibleCategoryIndexes();
    if (visible.isEmpty) return;
    if (visible.contains(state.categoryIndex)) return _leaveMissingRow();
    _abandonLearning();
    state = SettingsNavState(categoryIndex: visible.first);
  }

  /// The cursor moves to a neighbour when its row goes away or is disabled.
  /// Learning a button or setting a value ends with the row.
  void _leaveMissingRow() {
    final cursor = state.cursor;
    if (cursor is! ContentCursor) return;
    final rows = _selectable();
    if (rows.contains(cursor.rowIndex)) return;
    // A read-only page: nowhere to walk, the page itself is what is shown.
    if (rows.isEmpty && cursor.subPage != null && cursor.activity is Browsing) {
      return;
    }
    _abandonLearning();
    state = rows.isEmpty
        ? SettingsNavState(categoryIndex: state.categoryIndex)
        : state.onRow(
            rows.lastWhere(
              (i) => i < cursor.rowIndex,
              orElse: () => rows.first,
            ),
          );
  }

  /// The input service would otherwise keep capturing for a row that is gone.
  void _abandonLearning() {
    if (state.activity is LearningButton) {
      ref.read(inputServiceProvider).cancelLearn();
    }
  }

  /// Rows of [category] that can take the focus: inactive ones are skipped.
  List<int> _rowsOf(CatDef category) => category.embedsGameConfig
      // One stop: the game configuration walks its own rows.
      ? const [0]
      : category.listsApplications
      ? _applicationListRows()
      : _withoutEmptySlots(
          category,
          category.selectableRowIndexesFor(
            ref.read(settingsProvider),
            _capabilities,
          ),
        );

  /// Connections: a place no network or device takes has no row.
  List<int> _withoutEmptySlots(CatDef category, List<int> rows) {
    if (category.rows.every((row) => row.slot == null)) return rows;
    final hub = ref.read(connectionsHubProvider);
    return [
      for (final index in rows)
        if (category.rows[index].slot case null)
          index
        else if (hub[category.rows[index].slot!] != null)
          index,
    ];
  }

  /// "Add an application", then one row per application the filter lets
  /// through: row `i + 1` is the application `i` of the configuration.
  List<int> _applicationListRows() {
    final filter = ref.read(applicationFilterProvider);
    return [
      0,
      for (final (index, entry) in _applications.indexed)
        if (filter.matches(entry)) index + 1,
    ];
  }

  /// Rows of a declarative sub-menu [parent] that can take the focus.
  List<int> _subMenuRowsOf(RowDef parent) => parent.selectableSubRowIndexesFor(
    ref.read(settingsProvider),
    _capabilities,
  );

  /// Rows the cursor walks in what the content pane shows.
  List<int> _selectable() => switch (state.subPage) {
    null => _rowsOf(state.category),
    SubMenuSubPage(:final returnRow) => switch (state.category.rows
        .elementAtOrNull(returnRow)) {
      final parent? => _subMenuRowsOf(parent),
      null => const [],
    },
    GameFoldersSubPage() => List.generate(
      ref.read(settingsProvider).sources.gameFolders.length + 1,
      (i) => i,
    ),
    AddApplicationSubPage() => List.generate(
      (ref.read(installedApplicationsProvider).value?.length ?? 0) + 1,
      (i) => i,
    ),
    GameConfigSubPage() => const [],
    LogViewerSubPage() => const [],
    HealthSubPage() => List.generate(
      ref.read(systemHealthProvider).value?.length ?? 0,
      (i) => i,
    ),
    ActivityStatsSubPage() => List.generate(
      ref.read(activityStatsProvider).displayRowCount,
      (i) => i,
    ),
    ConnectionsSubPage(:final list) => List.generate(
      ref.read(connectionEntriesProvider(list)).length,
      (i) => i,
    ),
    WifiNetworkSubPage(:final ssid) => List.generate(
      ref.read(wifiPageProvider(ssid))?.items.length ?? 0,
      (i) => i,
    ),
    ApplicationSubPage(:final id) => _applicationRows(_entry(id)),
  };

  List<int> _applicationRows(MenuEntry? entry) => [
    if (entry != null)
      for (var i = 0; i < kApplicationRows.length; i++)
        if (kApplicationRows[i].isEnabled(entry, ref.read(settingsProvider))) i,
  ];

  /// Learning and setting a value keep the focus where it is.
  bool get _busy => state.activity is! Browsing;

  /// Holds the focus on the selected row, starting from position [value] of
  /// its editor.
  bool startEditing(int value) {
    final cursor = state.cursor;
    if (_busy || cursor is! ContentCursor) return false;
    final editable = switch (cursor.subPage) {
      null || SubMenuSubPage() =>
        state.row?.editor != null || state.row?.machineEditor != null,
      ApplicationSubPage() => kApplicationRows[cursor.rowIndex].editor != null,
      AddApplicationSubPage() ||
      GameFoldersSubPage() ||
      GameConfigSubPage() ||
      ConnectionsSubPage() ||
      WifiNetworkSubPage() ||
      ActivityStatsSubPage() ||
      LogViewerSubPage() ||
      HealthSubPage() => false,
    };
    if (!editable) return false;
    state = state.doing(EditingValue(value));
    return true;
  }

  /// Moves the value being set by [direction] steps, large ones when
  /// [large]; false at the bound.
  bool adjust(int direction, {bool large = false}) {
    final cursor = state.cursor;
    final value = state.editValue;
    if (cursor is! ContentCursor || value == null) return false;
    final int? next;
    switch (cursor.subPage) {
      case null:
      case SubMenuSubPage():
        next = switch (state.row) {
          RowDef(:final machineEditor?) => machineEditor.move(
            ref.read(settingsViewProvider),
            value,
            direction,
            large: large,
          ),
          final row => row?.editor?.move(
            ref.read(settingsProvider),
            value,
            direction,
            large: large,
          ),
        };
      case ApplicationSubPage(:final id):
        final entry = _entry(id);
        next = entry == null
            ? null
            : kApplicationRows[cursor.rowIndex].editor?.move(
                entry,
                value,
                direction,
                large: large,
              );
      case AddApplicationSubPage():
      case GameFoldersSubPage():
      case GameConfigSubPage():
      case ConnectionsSubPage():
      case WifiNetworkSubPage():
      case ActivityStatsSubPage():
      case LogViewerSubPage():
      case HealthSubPage():
        next = null;
    }
    if (next == null || next == value) return false;
    state = state.doing(EditingValue(next));
    return true;
  }

  /// Moves the colour being chosen one line of the grid up or down; a shorter
  /// last line gives its last colour. False at the edge.
  bool adjustLine(int direction) {
    final value = state.editValue;
    final row = state.row;
    final editor = row?.editor;
    if (value == null || editor == null || row?.look != RowLook.swatches) {
      return false;
    }
    const columns = RowLook.swatchColumns;
    final settings = ref.read(settingsProvider);
    final first = editor.min(settings);
    final last = editor.max(settings);
    final line = (value - first) ~/ columns + direction;
    if (line < 0 || line > (last - first) ~/ columns) return false;
    final column = _column.of(state, (value - first) % columns);
    state = state.doing(
      EditingValue(math.min(first + line * columns + column, last)),
    );
    _column.keep(state, column);
    return true;
  }

  /// Lets go of the edited row; the caller saves the value or drops it.
  void stopEditing() {
    if (state.activity is EditingValue) state = state.doing(const Browsing());
  }

  /// The selected row waits for the next gesture.
  void startLearning() {
    if (!_busy) state = state.doing(const LearningButton());
  }

  void stopLearning() {
    if (state.activity is LearningButton) state = state.doing(const Browsing());
  }

  bool up() => _step(-1);

  bool down() => _step(1);

  /// One row in the content pane, one category in the sidebar.
  bool _step(int direction) {
    if (_busy) return false;
    switch (state.cursor) {
      case ContentCursor(:final rowIndex):
        final rows = _selectable();
        final line = _lineOf(rowIndex);
        final next = direction < 0
            ? rows.where((i) => _lineOf(i) < line).lastOrNull
            : rows.where((i) => _lineOf(i) > line).firstOrNull;
        if (next == null) return false;
        // A line of several rows is entered by its start, or by the column the
        // cursor left through a full-width row.
        final column = _column.of(
          state,
          rows.where((i) => _lineOf(i) == line).toList().indexOf(rowIndex),
        );
        final entered = rows.where((i) => _lineOf(i) == _lineOf(next)).toList();
        state = state.onRow(entered[column.clamp(0, entered.length - 1)]);
        _column.keep(state, column);
      case SidebarCursor():
        final visible = _visibleCategoryIndexes();
        final pos = visible.indexOf(state.categoryIndex);
        final next = pos + direction;
        if (pos < 0 || next < 0 || next >= visible.length) return false;
        state = SettingsNavState(categoryIndex: visible[next]);
    }
    return true;
  }

  final _column = KeptPlace();

  /// Moves to the row on the left or right on the same line; false when there
  /// is none.
  bool alongLine(int direction) {
    final rowIndex = state.rowIndex;
    if (_busy || rowIndex == null) return false;
    final line = _lineOf(rowIndex);
    final beside = _selectable().where((i) => _lineOf(i) == line);
    final next = direction < 0
        ? beside.where((i) => i < rowIndex).lastOrNull
        : beside.where((i) => i > rowIndex).firstOrNull;
    if (next == null) return false;
    state = state.onRow(next);
    return true;
  }

  /// First row of the line [index] is drawn on: itself for a full-width row.
  int _lineOf(int index) {
    if (state.subPage != null) return index;
    final rows = state.category.rows;
    var first = index;
    while (rows.elementAtOrNull(first)?.besidePrevious ?? false) {
      first--;
    }
    return first;
  }

  /// Jumps up by [step] selectable rows in the content pane, clamped to the
  /// first row.
  bool pageUp([int step = 5]) => _pageBy(-step);

  /// Jumps down by [step] selectable rows in the content pane, clamped to the
  /// last row.
  bool pageDown([int step = 5]) => _pageBy(step);

  bool _pageBy(int delta) {
    final rowIndex = state.rowIndex;
    if (_busy || rowIndex == null || delta == 0) return false;
    final rows = _selectable();
    final int nextRow;
    if (delta < 0) {
      final above = rows.where((i) => i < rowIndex).toList();
      if (above.isEmpty) return false;
      final offset = above.length + delta;
      nextRow = above[offset < 0 ? 0 : offset];
    } else {
      final below = rows.where((i) => i > rowIndex).toList();
      if (below.isEmpty) return false;
      final offset = delta - 1;
      nextRow = below[offset >= below.length ? below.length - 1 : offset];
    }
    state = state.onRow(nextRow);
    return true;
  }

  bool intoContent() {
    if (_busy || state.onContent) return false;
    final row = _entryRow(state.categoryIndex);
    if (row == null) return false;
    state = state.onRow(row);
    _enterGameConfig();
    return true;
  }

  /// The row each category was left on, until Settings opens again.
  final _lastRows = <int, int>{};

  void _keepRow() {
    final row = state.subPage?.returnRow ?? state.rowIndex;
    if (row != null) _lastRows[state.categoryIndex] = row;
  }

  /// Where the cursor enters a category: the row it was left on, or the nearest
  /// one above when that row is gone. Null without any row.
  int? _entryRow(int categoryIndex) {
    final rows = _rowsOf(kSettingsSchema[categoryIndex]);
    final last = _lastRows[categoryIndex] ?? 0;
    return rows.where((i) => i <= last).lastOrNull ?? rows.firstOrNull;
  }

  /// The game configuration has its own cursor: it starts on a row, like any
  /// other category.
  void _enterGameConfig() {
    if (state.onContent && state.category.embedsGameConfig) {
      ref.read(gameConfigNavProvider.notifier).enterContent();
    }
  }

  /// The finger is on the game configuration this page shows: the cursor
  /// follows. False when the page shows something else.
  bool focusGameConfig() {
    if (state.subPage is GameConfigSubPage) return true;
    if (_busy || state.subPage != null || !state.category.embedsGameConfig) {
      return false;
    }
    if (!state.onContent) state = state.onRow(0);
    return true;
  }

  bool backToSidebar() {
    if (_busy || !state.onContent || state.subPage != null) return false;
    _keepRow();
    state = SettingsNavState(categoryIndex: state.categoryIndex);
    return true;
  }

  /// Opens the sub-page of the added application [id], from its row.
  bool openApplication(String id) {
    if (_entry(id) == null) return false;
    return _open((row) => ApplicationSubPage(id, row));
  }

  /// Opens the list an application is added from.
  bool openAddApplication() => _open(AddApplicationSubPage.new);

  /// Opens the list of game folders, from its row.
  bool openGameFolders() => _open(GameFoldersSubPage.new);

  /// Opens the global Game configuration sub-page inside the Settings tree.
  bool openGameConfig() => _open(GameConfigSubPage.new);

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

  /// Puts the cursor on row [index] of the page, or the nearest one.
  void moveTo(int index) {
    final rows = _selectable();
    if (rows.isEmpty) return;
    state = state.onRow(index.clamp(rows.first, rows.last));
  }

  void _reconcile(LauncherConfig? config) {
    if (config == null) return;
    switch (state.subPage) {
      case ApplicationSubPage(:final id, :final returnRow)
          when config.entryById(id) == null:
        // Whatever was asked about it goes with it.
        ref.read(textEntryProvider.notifier).cancel();
        ref.read(filePanelProvider.notifier).hide();
        dismissPrompt();
        final count = config.allEntries.length;
        state = SettingsNavState(
          categoryIndex: state.categoryIndex,
          cursor: ContentCursor(returnRow.clamp(0, count)),
        );
      case GameFoldersSubPage():
        _clampRow(config.settings.sources.gameFolders.length);
      case null when state.category.listsApplications:
        _clampRow(config.allEntries.length);
      case ApplicationSubPage():
      case AddApplicationSubPage():
      case GameConfigSubPage():
      case ConnectionsSubPage():
      case WifiNetworkSubPage():
      case ActivityStatsSubPage():
      case LogViewerSubPage():
      case HealthSubPage():
      case SubMenuSubPage():
      case null:
        break;
    }
    // The reload may have disabled the row under the cursor.
    _leaveMissingRow();
  }

  /// A list got shorter than where the cursor is.
  void _clampRow(int last) {
    if (state.rowIndex case final row? when row > last) {
      state = state.onRow(last);
    }
  }

  /// Closes the removal prompt or the band choice of Settings if it is up.
  void dismissPrompt() {
    if (ref.read(modalProvider) case RemoveConfirmState() || WifiBandState()) {
      ref.read(modalProvider.notifier).hide();
    }
  }

  bool nextCategory() => _turnCategory(1);

  bool previousCategory() => _turnCategory(-1);

  /// The next category round the list. False on a sub-page: only B leaves it.
  bool _turnCategory(int direction) {
    if (_busy || state.subPage != null) return false;
    final visible = _visibleCategoryIndexes();
    if (visible.length < 2) return false;
    final pos = visible.indexOf(state.categoryIndex);
    final target = visible[(pos + direction) % visible.length];
    _keepRow();
    final row = state.onContent ? _entryRow(target) : null;
    final next = SettingsNavState(categoryIndex: target);
    state = row == null ? next : next.onRow(row);
    _enterGameConfig();
    return true;
  }

  /// Touch: the cursor goes to category [index] in the sidebar. False when it
  /// already was there, is hidden, or while a row holds the focus.
  bool selectCategory(int index) {
    if (_busy || !_visibleCategoryIndexes().contains(index)) return false;
    if (!state.onContent && state.categoryIndex == index) return false;
    _keepRow();
    state = SettingsNavState(categoryIndex: index);
    return true;
  }

  /// Touch: the cursor goes to row [index] of the page, if that row can take
  /// it.
  bool selectRow(int index) {
    if (_busy || !_selectable().contains(index)) {
      return false;
    }
    if (state.rowIndex == index) return false;
    state = state.onRow(index);
    return true;
  }
}

/// The rows of a connection list, followed while something shows them.
final connectionEntriesProvider = Provider.autoDispose
    .family<List<ConnectionEntry>, ConnectionList>(
      (ref, list) => switch (list) {
        ConnectionList.wifi => wifiEntries(ref.watch(wifiStateProvider)),
        ConnectionList.bluetooth => bluetoothEntries(
          ref.watch(bluetoothStateProvider),
        ),
        ConnectionList.wireGuard => tunnelEntries(ref.watch(wireGuardProvider)),
      },
    );

/// The networks and devices laid out on the Connections page.
final connectionsHubProvider = Provider.autoDispose<ConnectionsHub>(
  (ref) => ConnectionsHub.of(
    ref.watch(wifiStateProvider),
    ref.watch(bluetoothStateProvider),
  ),
);

/// Keeps the cursor on its network or device while the page is on screen.
final connectionsHubCursorProvider = Provider.autoDispose<void>((ref) {
  ref.listen(
    connectionsHubProvider,
    (previous, next) => ref
        .read(settingsNavProvider.notifier)
        .followHub(previous ?? const ConnectionsHub(), next),
  );
});

/// Whether the page of a network shows why to stay on one access point.
final wifiHelpOpenProvider = NotifierProvider<WifiHelpNotifier, bool>(
  WifiHelpNotifier.new,
);

class WifiHelpNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;
  void close() => state = false;
}

/// Keeps the cursor on its entry while the list is on screen.
final connectionCursorProvider = Provider.autoDispose
    .family<void, ConnectionList>((ref, list) {
      ref.listen(
        connectionEntriesProvider(list),
        (previous, next) => ref
            .read(settingsNavProvider.notifier)
            .followConnections(list, previous ?? const [], next),
      );
    });

/// The page of a saved network; null once it is forgotten or out of range.
final wifiPageProvider = Provider.autoDispose.family<WifiPage?, String>((
  ref,
  ssid,
) {
  final network = ref.watch(
    wifiStateProvider.select(
      (state) => switch (state) {
        WifiReady(:final networks) =>
          networks.where((n) => n.ssid == ssid && n.saved).firstOrNull,
        WifiOff() || WifiUnavailable() => null,
      },
    ),
  );
  if (network == null) return null;
  return WifiPage(
    network,
    details: ref.watch(wifiDetailsProvider(ssid)),
    helpOpen: ref.watch(wifiHelpOpenProvider),
  );
});

/// Keeps the cursor on its row while the page of a network is on screen.
final wifiPageCursorProvider = Provider.autoDispose.family<void, String>((
  ref,
  ssid,
) {
  ref.listen(
    wifiPageProvider(ssid),
    (previous, next) => ref
        .read(settingsNavProvider.notifier)
        .followWifiPage(ssid, previous, next),
  );
});

/// Ce que la machine sait faire : décide des lignes présentes.
final machineCapabilitiesProvider = Provider.autoDispose<MachineCapabilities>((
  ref,
) {
  // Une manette branchée peut apporter ses moteurs et ses LED : on redemande.
  ref.watch(gamepadCountProvider);
  return MachineCapabilities(
    screenBlanking: ref.watch(screenPowerPortProvider).isSupported,
    chargeLimit: ref.watch(chargeLimitProvider.select((c) => c.isSupported)),
    panelSaving: ref.watch(panelSavingSupportedProvider).value ?? false,
    hasBattery: ref.watch(batteryStatusProvider.select((b) => b != null)),
    canLearnGuide: ref.watch(inputServiceProvider).canLearn,
    ledControl: ref.watch(ledPortProvider).isSupported,
    rumbleControl: ref.watch(rumblePortProvider).isAvailable(),
    hasControllerProfile: ref.watch(controllerProfilePortProvider).isSupported,
    hasDesktopMode: ref.watch(desktopModeAvailableProvider).value ?? false,
  );
});

/// The rates the screen offers, from the slowest; none when the session cannot
/// set them.
final _screenRatesProvider = Provider.autoDispose<List<int>>((ref) {
  final (rate, rates) = ref.watch(
    perfMenuProvider.select(
      (p) => (p.display.refreshRate, p.display.screenRates),
    ),
  );
  return rate == null ? const [] : ([...rates]..sort());
});

/// What the machine itself keeps, from the providers the quick menu uses.
final _machineValuesProvider = Provider.autoDispose<MachineValues>((ref) {
  final (brightness, volume) = ref.watch(
    quickSettingsProvider.select((q) => (q.brightness, q.volume)),
  );
  return MachineValues(
    loaded: ref.watch(quickValuesReadProvider),
    brightness: brightness,
    externalScreen: ref.watch(onExternalScreenProvider),
    volume: volume,
    audioRoutes: ref.watch(audioRoutesProvider),
    toggles: ref.watch(systemTogglesProvider),
    sensors: ref.watch(padSensorsProvider),
    refreshRate: ref.watch(
      perfMenuProvider.select((p) => p.display.refreshRate),
    ),
    screenRates: ref.watch(_screenRatesProvider),
    controllers: ref.watch(detectedControllersProvider),
    targetGamepad: ref.watch(globalTargetGamepadProvider),
  );
});

/// Valeurs dynamiques pour l'écran de réglages.
/// Filtré par .select() : ignore les modifications des autres réglages.
/// autoDispose : ne garde pas le flux réseau ouvert hors des Paramètres.
final settingsViewProvider = Provider.autoDispose<SettingsView>((ref) {
  final strings = ref.watch(stringsProvider);
  final rawGuide = ref.watch(settingsProvider.select((s) => s.guideBinding));
  final gamepadCount = ref.watch(gamepadCountProvider);

  Binding guideBinding;
  try {
    guideBinding = Binding.decode(rawGuide);
  } catch (e) {
    Log.settings.warning(
      'Invalid guide binding in settingsViewProvider: "$rawGuide"',
    );
    guideBinding = Binding.defaultGuide;
  }

  final games = ref.watch(gameExecutablesProvider);
  final system = ref.watch(systemInfoProvider);
  // Only the address matters here: Wi-Fi signal bars must not rebuild Settings.
  final address = ref.watch(
    networkStatusProvider.select(
      (network) => switch (network) {
        NetworkWired(:final address) ||
        NetworkWireless(:final address) => address,
        _ => null,
      },
    ),
  );

  // Both follow the system while Settings is open.
  ref.watch(connectivityFollowerProvider);
  ref.watch(wireGuardFollowerProvider);

  return SettingsView(
    guideBinding: guideBinding,
    gamepadCount: gamepadCount,
    detectedGames: switch (games) {
      _ when games.isLoading => strings.text('Scanning…'),
      AsyncError(error: GameLibraryException(:final message)) => strings.text(
        message,
      ),
      AsyncError() => strings.text('Unavailable'),
      _ => strings.gameCount(games.value?.length ?? 0),
    },
    windowsGames: ref.watch(gameLibraryPortProvider).windowsGamesLabel,
    applications: ref.watch(
      configProvider.select((c) => c.value?.allEntries ?? const <MenuEntry>[]),
    ),
    // Loading and failure both leave the machine's rows empty, never wrong.
    system: system.value ?? const SystemInfo(),
    address: address,
    capabilities: ref.watch(machineCapabilitiesProvider),
    chargeLimit: ref.watch(chargeLimitProvider),
    energyForecast: EnergyForecast.from(
      ref.watch(energyLogProvider).value ?? const {},
      fullWattHours: ref.watch(
        batteryStatusProvider.select((battery) => battery?.fullWattHours),
      ),
    ),
    radios: ref.watch(connectivityProvider),
    wifi: ref.watch(wifiStateProvider),
    bluetooth: ref.watch(bluetoothStateProvider),
    wireGuard: ref.watch(wireGuardProvider),
    appUpdate: ref.watch(appUpdateProvider),
    // Summary row only displays totals and game count; computing without the
    // full catalogue avoids flushing catalogProviders while Settings mounts.
    activityStats: computeActivityStats(
      playTimes: ref.watch(playTimeProvider).value ?? const {},
      launchHistory: ref.watch(launchHistoryProvider).value ?? const [],
      catalogTitles: const {},
    ),
    machine: ref.watch(_machineValuesProvider),
    // Already read by the perf menu the machine values come from.
    globalProfileSettings: ref.watch(
      perfProfilesProvider.select((profiles) {
        final global = profiles.value?.global;
        return global == null
            ? 0
            : global.fields.length + global.enhancements.length;
      }),
    ),
  );
});
