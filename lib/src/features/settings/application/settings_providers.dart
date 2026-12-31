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
import 'package:launcher_network/launcher_network.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_search_state.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/installed_applications.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/connectivity/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/energy/application/energy_log.dart';
import 'package:switch_launcher/src/features/energy/models/energy_forecast.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/power/models/sleep_timer_state.dart';
import 'package:switch_launcher/src/features/profile/application/activity_stats_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/machine_readings.dart';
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
import 'package:switch_launcher/src/providers/power_providers.dart';
import 'package:switch_launcher/src/providers/rumble_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/providers/system_providers.dart';
import 'package:switch_launcher/src/providers/update_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/navigation/kept_place.dart';

part 'settings_nav_editing.dart';
part 'settings_nav_movement.dart';
part 'settings_nav_subpages.dart';
part 'settings_view_providers.dart';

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

abstract class _SettingsNavBase extends Notifier<SettingsNavState> {
  final _column = KeptPlace();

  bool get _busy;
  MenuEntry? _entry(String id);
  List<MenuEntry> get _applications;
  List<int> _visibleCategoryIndexes();
  List<int> _rowsOf(CatDef category);
  List<int> _subMenuRowsOf(RowDef parent);
  List<int> _selectable();
  void _leaveMissingRow();
  void dismissPrompt();
  void moveTo(int index);
}

class SettingsNavNotifier extends _SettingsNavBase
    with _SettingsNavEditing, _SettingsNavMovement, _SettingsNavSubPages {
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

  @override
  MenuEntry? _entry(String id) => ref.read(configProvider).value?.entryById(id);

  @override
  List<MenuEntry> get _applications =>
      ref.read(configProvider).value?.allEntries ?? const [];

  MachineCapabilities get _capabilities =>
      ref.read(machineCapabilitiesProvider);

  @override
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
  @override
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

  /// Rows of [category] that can take the focus: inactive ones are skipped.
  @override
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

  /// "Sync library" (-1) beside "Add an application" (0), then one row per
  /// application the filter lets through: row `i + 1` is manual application
  /// `i`, followed by auto-detected catalogue applications (Steam, Flatpak,
  /// emulation, local game folders).
  List<int> _applicationListRows() {
    final filter = ref.read(applicationFilterProvider);
    final detected = ref.read(detectedApplicationsProvider);
    final manualCount = _applications.length;
    return [
      -1,
      0,
      for (final (index, entry) in _applications.indexed)
        if (filter.matches(entry)) index + 1,
      for (final (index, app) in detected.indexed)
        if (filter.matchesCatalog(app)) manualCount + 1 + index,
    ];
  }

  /// Rows of a declarative sub-menu [parent] that can take the focus.
  @override
  List<int> _subMenuRowsOf(RowDef parent) => parent.selectableSubRowIndexesFor(
    ref.read(settingsProvider),
    _capabilities,
  );

  /// Rows the cursor walks in what the content pane shows.
  @override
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
      (ref.read(systemHealthProvider).value?.length ?? 0) +
          (ref.read(moduleStatusesProvider).value?.length ?? 0),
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
    CatalogApplicationSubPage(:final catalogId) => _catalogApplicationRows(
      catalogId,
    ),
    ArtworkSubPage(:final canBrowseLocal, :final target) =>
      canBrowseLocal && target.manualEntryId != null
          ? const [0, 1, 2, 3]
          : const [0, 1, 2],
  };

  List<int> _catalogApplicationRows(String catalogId) {
    final hidden = ref
        .read(settingsProvider)
        .home
        .hiddenEntryIds
        .contains(catalogId);
    return [
      for (final field in CatalogAppField.values)
        if (field != CatalogAppField.favorite || !hidden) field.index,
    ];
  }

  List<int> _applicationRows(MenuEntry? entry) => [
    if (entry != null)
      for (var i = 0; i < kApplicationRows.length; i++)
        if (kApplicationRows[i].isEnabled(entry, ref.read(settingsProvider))) i,
  ];

  void _reconcile(LauncherConfig? config) {
    if (config == null) return;
    switch (state.subPage) {
      case ApplicationSubPage(:final id, :final returnRow)
          when config.entryById(id) == null:
      case ArtworkSubPage(
            parent: ApplicationSubPage(:final id, :final returnRow),
          )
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
      case CatalogApplicationSubPage():
      case ArtworkSubPage():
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
  @override
  void dismissPrompt() {
    if (ref.read(modalProvider) case RemoveConfirmState() || WifiBandState()) {
      ref.read(modalProvider.notifier).hide();
    }
  }
}
