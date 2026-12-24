// UI state layer — Riverpod notifiers replacing the old ChangeNotifiers.
//
// Pure, synchronous view state: home-grid focus, settings-screen navigation,
// pause overlay selection and the transient toast. Each holds an immutable
// snapshot and exposes intent methods the shell/input router invoke; widgets
// watch the derived providers. No I/O, no Sway, no FFI here.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';

import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/application/games_provider.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/system/models/system_info.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/led_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/providers/rumble_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/providers/system_providers.dart';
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
    // Capabilities can resolve after entering Settings; keep the cursor on a
    // visible category.
    ref.listen(chargeLimitProvider, (_, _) => _reconcileVisibleCategory());
    ref.listen(
      batteryStatusProvider.select((b) => b != null),
      (_, _) => _reconcileVisibleCategory(),
    );
    return const SettingsNavState();
  }

  void enter() {
    // One may have been installed since the last visit.
    unawaited(ref.read(missingEnhancementsProvider.notifier).refresh());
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

  List<int> _visibleCategoryIndexes() {
    final screenBlanking = ref.read(screenPowerPortProvider).isSupported;
    final chargeLimit = ref.read(chargeLimitProvider).isSupported;
    final hasBattery = ref.read(batteryStatusProvider) != null;
    final canLearnGuide = ref.read(inputServiceProvider).canLearn;
    final ledControl = ref.read(ledPortProvider).isSupported;
    final rumbleControl = ref.read(rumblePortProvider).isAvailable();
    final missing = ref.read(missingEnhancementsProvider);
    return [
      for (var i = 0; i < kSettingsSchema.length; i++)
        if (kSettingsSchema[i].isShown(
          screenBlanking: screenBlanking,
          chargeLimit: chargeLimit,
          hasBattery: hasBattery,
          canLearnGuide: canLearnGuide,
          ledControl: ledControl,
          rumbleControl: rumbleControl,
          missing: missing,
        ))
          i,
    ];
  }

  void _reconcileVisibleCategory() {
    final visible = _visibleCategoryIndexes();
    if (visible.isEmpty || visible.contains(state.categoryIndex)) return;
    _selectCategory(visible.first);
    state = state.copyWith(onContent: false);
  }

  /// Rows of [category] that can take the focus: inactive ones are skipped.
  List<int> _rowsOf(CatDef category) => category.listsApplications
      // "Add an application…", then one row per application.
      ? List.generate(_applications.length + 1, (i) => i)
      : category.selectableRowIndexesFor(
          ref.read(settingsProvider),
          screenBlanking: ref.read(screenPowerPortProvider).isSupported,
          chargeLimit: ref.read(chargeLimitProvider).isSupported,
          hasBattery: ref.read(batteryStatusProvider) != null,
          canLearnGuide: ref.read(inputServiceProvider).canLearn,
          ledControl: ref.read(ledPortProvider).isSupported,
          rumbleControl: ref.read(rumblePortProvider).isAvailable(),
          missing: ref.read(missingEnhancementsProvider),
        );

  /// Rows of a declarative sub-menu [parent] that can take the focus.
  List<int> _subMenuRowsOf(RowDef parent) => parent.selectableSubRowIndexesFor(
    ref.read(settingsProvider),
    screenBlanking: ref.read(screenPowerPortProvider).isSupported,
    chargeLimit: ref.read(chargeLimitProvider).isSupported,
    hasBattery: ref.read(batteryStatusProvider) != null,
    canLearnGuide: ref.read(inputServiceProvider).canLearn,
    ledControl: ref.read(ledPortProvider).isSupported,
    rumbleControl: ref.read(rumblePortProvider).isAvailable(),
    missing: ref.read(missingEnhancementsProvider),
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
      ref.read(settingsProvider).gameFolders.length + 1,
      (i) => i,
    ),
    GameConfigSubPage() => const [],
    ApplicationSubPage(:final id) => _applicationRows(_entry(id)),
  };

  static List<int> _applicationRows(MenuEntry? entry) => [
    if (entry != null)
      for (var i = 0; i < kApplicationRows.length; i++)
        if (kApplicationRows[i].isEnabled(entry)) i,
  ];

  /// Learning and setting a value keep the focus where it is.
  bool get _busy => state.learning || state.editing;

  /// Holds the focus on the selected row, starting from position [value] of
  /// its editor.
  bool startEditing(int value) {
    final editable = switch (state.subPage) {
      null || SubMenuSubPage() => state.row?.editor != null,
      ApplicationSubPage() => kApplicationRows[state.rowIndex].editor != null,
      GameFoldersSubPage() || GameConfigSubPage() => false,
    };
    if (_busy || !state.onContent || !editable) return false;
    state = state.copyWith(editValue: value);
    return true;
  }

  /// Moves the value being set by [direction] steps, large ones when
  /// [large]; false at the bound.
  bool adjust(int direction, {bool large = false}) {
    final value = state.editValue;
    if (value == null) return false;
    final int? next;
    switch (state.subPage) {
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
            : kApplicationRows[state.rowIndex].editor?.move(
                entry,
                value,
                direction,
                large: large,
              );
      case GameFoldersSubPage():
      case GameConfigSubPage():
        next = null;
    }
    if (next == null || next == value) return false;
    state = state.copyWith(editValue: next);
    return true;
  }

  /// Lets go of the edited row; the caller saves the value or drops it.
  void stopEditing() => state = state.copyWith(clearEditValue: true);

  bool up() {
    if (_busy) return false;
    if (state.onContent) {
      final above = _selectable().where((i) => i < state.rowIndex);
      if (above.isNotEmpty) {
        state = state.copyWith(rowIndex: above.last);
        return true;
      }
    } else {
      final visible = _visibleCategoryIndexes();
      final pos = visible.indexOf(state.categoryIndex);
      if (pos > 0) {
        state = state.copyWith(categoryIndex: visible[pos - 1], rowIndex: 0);
        return true;
      }
    }
    return false;
  }

  bool down() {
    if (_busy) return false;
    if (state.onContent) {
      final below = _selectable().where((i) => i > state.rowIndex);
      if (below.isNotEmpty) {
        state = state.copyWith(rowIndex: below.first);
        return true;
      }
    } else {
      final visible = _visibleCategoryIndexes();
      final pos = visible.indexOf(state.categoryIndex);
      if (pos >= 0 && pos < visible.length - 1) {
        state = state.copyWith(categoryIndex: visible[pos + 1], rowIndex: 0);
        return true;
      }
    }
    return false;
  }

  /// Jumps up by [step] selectable rows in the content pane, clamped to the
  /// first row.
  bool pageUp([int step = 5]) => _pageBy(-step);

  /// Jumps down by [step] selectable rows in the content pane, clamped to the
  /// last row.
  bool pageDown([int step = 5]) => _pageBy(step);

  bool _pageBy(int delta) {
    if (_busy || !state.onContent || delta == 0) return false;
    final rows = _selectable();
    final int nextRow;
    if (delta < 0) {
      final above = rows.where((i) => i < state.rowIndex).toList();
      if (above.isEmpty) return false;
      final offset = above.length + delta;
      nextRow = above[offset < 0 ? 0 : offset];
    } else {
      final below = rows.where((i) => i > state.rowIndex).toList();
      if (below.isEmpty) return false;
      final offset = delta - 1;
      nextRow = below[offset >= below.length ? below.length - 1 : offset];
    }
    state = state.copyWith(rowIndex: nextRow);
    return true;
  }

  bool intoContent() {
    if (_busy || state.onContent) return false;
    final selectable = _selectable();
    if (selectable.isEmpty) return false;
    state = state.copyWith(onContent: true, rowIndex: selectable.first);
    return true;
  }

  bool backToSidebar() {
    if (_busy || !state.onContent || state.subPage != null) return false;
    state = state.copyWith(onContent: false);
    return true;
  }

  /// Opens the sub-page of the added application [id], from its row.
  bool openApplication(String id) {
    if (_busy || state.subPage != null || _entry(id) == null) return false;
    _open(ApplicationSubPage(id, state.rowIndex));
    return true;
  }

  /// Opens the list of game folders, from its row.
  bool openGameFolders() {
    if (_busy || state.subPage != null) return false;
    _open(GameFoldersSubPage(state.rowIndex));
    return true;
  }

  /// Opens the global Game configuration sub-page inside the Settings tree.
  bool openGameConfig() {
    if (_busy || state.subPage != null) return false;
    _open(GameConfigSubPage(state.rowIndex));
    return true;
  }

  /// Opens the declarative sub-menu belonging to the focused row.
  bool openSubMenu() {
    if (_busy || state.subPage != null) return false;
    final parent = state.row;
    if (parent == null || !parent.isSubMenu) return false;
    final subRows = _subMenuRowsOf(parent);
    state = state.copyWith(
      subPage: SubMenuSubPage(state.rowIndex),
      onContent: true,
      rowIndex: subRows.isEmpty ? 0 : subRows.first,
    );
    return true;
  }

  void _open(SettingsSubPage page) =>
      state = state.copyWith(subPage: page, onContent: true, rowIndex: 0);

  /// Back to the category, cursor on the row the sub-page was opened from.
  bool closeSubPage() {
    final page = state.subPage;
    if (page == null) return false;
    final rows = _rowsOf(state.category);
    state = SettingsNavState(
      categoryIndex: state.categoryIndex,
      rowIndex: rows.isEmpty ? 0 : page.returnRow.clamp(rows.first, rows.last),
      onContent: rows.isNotEmpty,
    );
    return true;
  }

  /// Puts the cursor on row [index] of the page, or the nearest one.
  void moveTo(int index) {
    final rows = _selectable();
    if (rows.isEmpty) return;
    state = state.copyWith(
      onContent: true,
      rowIndex: index.clamp(rows.first, rows.last),
    );
  }

  void _reconcile(LauncherConfig? config) {
    if (config == null) return;
    switch (state.subPage) {
      case ApplicationSubPage(:final id, :final returnRow):
        if (config.entryById(id) != null) return;
        // Whatever was asked about it goes with it.
        ref.read(textEntryProvider.notifier).cancel();
        ref.read(filePanelProvider.notifier).hide();
        dismissPrompt();
        final count = config.allEntries.length;
        state = SettingsNavState(
          categoryIndex: state.categoryIndex,
          rowIndex: returnRow.clamp(0, count),
          onContent: true,
        );
      case GameFoldersSubPage():
        final count = config.settings.gameFolders.length;
        if (state.rowIndex > count) state = state.copyWith(rowIndex: count);
      case GameConfigSubPage():
        break;
      case SubMenuSubPage():
        break;
      case null:
        final count = config.allEntries.length;
        if (state.category.listsApplications && state.rowIndex > count) {
          state = state.copyWith(rowIndex: count);
        }
    }
  }

  /// Closes the removal prompt of Settings if it is up.
  void dismissPrompt() {
    if (ref.read(modalProvider) is RemoveConfirmState) {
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
    state = state.copyWith(
      categoryIndex: categoryIndex,
      rowIndex: selectable.isEmpty ? 0 : selectable.first,
      onContent: state.onContent && selectable.isNotEmpty,
      clearSubPage: true,
    );
  }

  /// Touch: the cursor goes to category [index] in the sidebar. False when it
  /// already was there, is hidden, or while a row holds the focus.
  bool selectCategory(int index) {
    if (_busy || !_visibleCategoryIndexes().contains(index)) return false;
    if (!state.onContent && state.categoryIndex == index) return false;
    _selectCategory(index);
    state = state.copyWith(onContent: false);
    return true;
  }

  /// Touch: the cursor goes to row [index] of the page, if that row can take
  /// it.
  bool selectRow(int index) {
    if (_busy || !_selectable().contains(index)) {
      return false;
    }
    if (state.onContent && state.rowIndex == index) return false;
    state = state.copyWith(onContent: true, rowIndex: index);
    return true;
  }

  void setLearning({required bool learning}) =>
      state = state.copyWith(learning: learning);
}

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
    screenBlanking: ref.watch(screenPowerPortProvider).isSupported,
    chargeLimit: ref.watch(chargeLimitProvider),
    hasBattery: ref.watch(batteryStatusProvider.select((b) => b != null)),
    canLearnGuide: ref.watch(inputServiceProvider).canLearn,
    ledControl: ref.watch(ledPortProvider).isSupported,
    rumbleControl: ref.watch(rumblePortProvider).isAvailable(),
    missingEnhancements: ref.watch(missingEnhancementsProvider),
  );
});
