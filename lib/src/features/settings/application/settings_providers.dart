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
import 'package:switch_launcher/src/features/catalog/application/installed_applications.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/application/games_provider.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/features/profile/application/activity_stats_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/models/wifi_band_state.dart';
import 'package:switch_launcher/src/features/system/models/system_info.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/bluetooth_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/desktop_mode_providers.dart';
import 'package:switch_launcher/src/providers/diagnostics_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/led_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/providers/rumble_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/providers/system_providers.dart';
import 'package:switch_launcher/src/providers/update_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

// --- Settings-screen navigation ---------------------------------------------

final settingsNavProvider =
    NotifierProvider<SettingsNavNotifier, SettingsNavState>(
      SettingsNavNotifier.new,
    );

class SettingsNavNotifier extends Notifier<SettingsNavState> {
  @override
  SettingsNavState build() {
    // Entries and folders can go away under the cursor (removal, reload from
    // disk): the pages follow the configuration.
    ref.listen(configProvider, (_, next) => _reconcile(next.value));
    // Capabilities can resolve or change after entering Settings; keep the
    // cursor on a visible category and row.
    ref.listen(machineCapabilitiesProvider, (_, _) => _reconcileCapabilities());
    return const SettingsNavState();
  }

  void enter() {
    ref.invalidate(machineCapabilitiesProvider);
    // The desktop may have changed it.
    unawaited(ref.read(chargeLimitProvider.notifier).refresh());
    final visible = _visibleCategoryIndexes();
    state = SettingsNavState(
      categoryIndex: visible.isEmpty ? 0 : visible.first,
    );
  }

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
  List<int> _rowsOf(CatDef category) => category.listsApplications
      // "Add an application…", then one row per application.
      ? List.generate(_applications.length + 1, (i) => i)
      : category.selectableRowIndexesFor(
          ref.read(settingsProvider),
          _capabilities,
        );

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

  static List<int> _applicationRows(MenuEntry? entry) => [
    if (entry != null)
      for (var i = 0; i < kApplicationRows.length; i++)
        if (kApplicationRows[i].isEnabled(entry)) i,
  ];

  /// Learning and setting a value keep the focus where it is.
  bool get _busy => state.activity is! Browsing;

  /// Holds the focus on the selected row, starting from position [value] of
  /// its editor.
  bool startEditing(int value) {
    final cursor = state.cursor;
    if (_busy || cursor is! ContentCursor) return false;
    final editable = switch (cursor.subPage) {
      null || SubMenuSubPage() => state.row?.editor != null,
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
        next = state.row?.editor?.move(
          ref.read(settingsProvider),
          value,
          direction,
          large: large,
        );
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
        final next = direction < 0
            ? rows.where((i) => i < rowIndex).lastOrNull
            : rows.where((i) => i > rowIndex).firstOrNull;
        if (next == null) return false;
        state = state.onRow(next);
      case SidebarCursor():
        final visible = _visibleCategoryIndexes();
        final pos = visible.indexOf(state.categoryIndex);
        final next = pos + direction;
        if (pos < 0 || next < 0 || next >= visible.length) return false;
        state = SettingsNavState(categoryIndex: visible[next]);
    }
    return true;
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
    final selectable = _selectable();
    if (selectable.isEmpty) return false;
    state = state.onRow(selectable.first);
    return true;
  }

  bool backToSidebar() {
    if (_busy || !state.onContent || state.subPage != null) return false;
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

  /// Opens the page of the saved network [ssid], from the list.
  bool openWifiNetwork(String ssid) {
    final list = state.subPage;
    if (_busy || list is! ConnectionsSubPage) return false;
    state = SettingsNavState(
      categoryIndex: state.categoryIndex,
      cursor: ContentCursor(0, subPage: WifiNetworkSubPage(ssid, list)),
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
    if (page is WifiNetworkSubPage) {
      final row = ref
          .read(connectionEntriesProvider(page.list.list))
          .indexWhere((entry) => entry.key == page.ssid);
      state = SettingsNavState(
        categoryIndex: state.categoryIndex,
        cursor: ContentCursor(math.max(0, row), subPage: page.list),
      );
      return true;
    }
    final rows = _rowsOf(state.category);
    final closed = SettingsNavState(categoryIndex: state.categoryIndex);
    state = rows.isEmpty
        ? closed
        : closed.onRow(page.returnRow.clamp(rows.first, rows.last));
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

  void nextCategory() {
    if (_busy) return;
    final visible = _visibleCategoryIndexes();
    if (visible.isEmpty) return;
    final pos = visible.indexOf(state.categoryIndex);
    _selectCategory(visible[(pos + 1) % visible.length]);
  }

  void previousCategory() {
    if (_busy) return;
    final visible = _visibleCategoryIndexes();
    if (visible.isEmpty) return;
    final pos = visible.indexOf(state.categoryIndex);
    final next = pos < 0
        ? visible.length - 1
        : (pos - 1 + visible.length) % visible.length;
    _selectCategory(visible[next]);
  }

  void _selectCategory(int categoryIndex) {
    final selectable = _rowsOf(kSettingsSchema[categoryIndex]);
    final next = SettingsNavState(categoryIndex: categoryIndex);
    state = state.onContent && selectable.isNotEmpty
        ? next.onRow(selectable.first)
        : next;
  }

  /// Touch: the cursor goes to category [index] in the sidebar. False when it
  /// already was there, is hidden, or while a row holds the focus.
  bool selectCategory(int index) {
    if (_busy || !_visibleCategoryIndexes().contains(index)) return false;
    if (!state.onContent && state.categoryIndex == index) return false;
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
  return WifiPage(network, ref.watch(wifiDetailsProvider(ssid)));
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
    hasBattery: ref.watch(batteryStatusProvider.select((b) => b != null)),
    canLearnGuide: ref.watch(inputServiceProvider).canLearn,
    ledControl: ref.watch(ledPortProvider).isSupported,
    rumbleControl: ref.watch(rumblePortProvider).isAvailable(),
    hasControllerProfile: ref.watch(controllerProfilePortProvider).isSupported,
    hasDesktopMode: ref.watch(desktopModeAvailableProvider).value ?? false,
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
  );
});
