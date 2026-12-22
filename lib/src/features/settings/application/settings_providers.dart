// UI state layer — Riverpod notifiers replacing the old ChangeNotifiers.
//
// Pure, synchronous view state: home-grid focus, settings-screen navigation,
// pause overlay selection and the transient toast. Each holds an immutable
// snapshot and exposes intent methods the shell/input router invoke; widgets
// watch the derived providers. No I/O, no Sway, no FFI here.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';

import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/application/games_provider.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/system/models/system_info.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/providers/system_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

// --- Settings-screen navigation ---------------------------------------------

final settingsNavProvider =
    NotifierProvider<SettingsNavNotifier, SettingsNavState>(
      SettingsNavNotifier.new,
    );

class SettingsNavNotifier extends Notifier<SettingsNavState> {
  @override
  SettingsNavState build() => const SettingsNavState();

  void enter() => state = const SettingsNavState();

  /// Rows of [category] that can take the focus: inactive ones are skipped.
  List<int> _selectable(CatDef category) => category.selectableRowIndexesFor(
    ref.read(settingsProvider),
    screenBlanking: ref.read(screenPowerPortProvider).isSupported,
  );

  /// Learning and setting a value keep the focus where it is.
  bool get _busy => state.learning || state.editing;

  /// Holds the focus on the selected row, starting from position [value] of
  /// its editor.
  bool startEditing(int value) {
    if (_busy || !state.onContent || state.row.editor == null) return false;
    state = state.copyWith(editValue: value);
    return true;
  }

  /// Moves the value being set by [direction] steps, large ones when
  /// [large]; false at the bound.
  bool adjust(int direction, {bool large = false}) {
    final (value, editor) = (state.editValue, state.row.editor);
    if (value == null || editor == null) return false;
    final settings = ref.read(settingsProvider);
    final next = editor.move(settings, value, direction, large: large);
    if (next == value) return false;
    state = state.copyWith(editValue: next);
    return true;
  }

  /// Lets go of the edited row; the caller saves the value or drops it.
  void stopEditing() => state = state.copyWith(clearEditValue: true);

  bool up() {
    if (_busy) return false;
    if (state.onContent) {
      final selectable = _selectable(state.category);
      final position = selectable.indexOf(state.rowIndex);
      if (position > 0) {
        state = state.copyWith(rowIndex: selectable[position - 1]);
        return true;
      }
    } else if (state.categoryIndex > 0) {
      state = state.copyWith(
        categoryIndex: state.categoryIndex - 1,
        rowIndex: 0,
      );
      return true;
    }
    return false;
  }

  bool down() {
    if (_busy) return false;
    if (state.onContent) {
      final selectable = _selectable(state.category);
      final position = selectable.indexOf(state.rowIndex);
      if (position >= 0 && position < selectable.length - 1) {
        state = state.copyWith(rowIndex: selectable[position + 1]);
        return true;
      }
    } else if (state.categoryIndex < kSettingsSchema.length - 1) {
      state = state.copyWith(
        categoryIndex: state.categoryIndex + 1,
        rowIndex: 0,
      );
      return true;
    }
    return false;
  }

  bool intoContent() {
    if (_busy || state.onContent) return false;
    final selectable = _selectable(state.category);
    if (selectable.isEmpty) return false;
    state = state.copyWith(onContent: true, rowIndex: selectable.first);
    return true;
  }

  bool backToSidebar() {
    if (_busy || !state.onContent) return false;
    state = state.copyWith(onContent: false);
    return true;
  }

  void nextCategory() {
    if (_busy) return;
    _selectCategory((state.categoryIndex + 1) % kSettingsSchema.length);
  }

  void previousCategory() {
    if (_busy) return;
    final len = kSettingsSchema.length;
    _selectCategory((state.categoryIndex - 1 + len) % len);
  }

  void _selectCategory(int categoryIndex) {
    final selectable = _selectable(kSettingsSchema[categoryIndex]);
    state = state.copyWith(
      categoryIndex: categoryIndex,
      rowIndex: selectable.isEmpty ? 0 : selectable.first,
      onContent: state.onContent && selectable.isNotEmpty,
    );
  }

  /// Touch: the cursor goes to category [index] in the sidebar. False when it
  /// already was there, or while a row holds the focus.
  bool selectCategory(int index) {
    if (_busy || index < 0 || index >= kSettingsSchema.length) return false;
    if (!state.onContent && state.categoryIndex == index) return false;
    _selectCategory(index);
    state = state.copyWith(onContent: false);
    return true;
  }

  /// Touch: the cursor goes to row [index] of the current category, if that
  /// row can take it.
  bool selectRow(int index) {
    if (_busy || !_selectable(state.category).contains(index)) {
      return false;
    }
    if (state.onContent && state.rowIndex == index) return false;
    state = state.copyWith(onContent: true, rowIndex: index);
    return true;
  }

  void setLearning(bool v) => state = state.copyWith(learning: v);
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
  );
});
