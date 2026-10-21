// UI state layer — Riverpod notifiers replacing the old ChangeNotifiers.
//
// Pure, synchronous view state: home-grid focus, settings-screen navigation,
// pause overlay selection and the transient toast. Each holds an immutable
// snapshot and exposes intent methods the shell/input router invoke; widgets
// watch the derived providers. No I/O, no Sway, no FFI here.

import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';

import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/application/games_provider.dart';
import 'package:switch_launcher/src/features/settings/application/moonlight_settings_provider.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

// --- Settings-screen navigation ---------------------------------------------

final settingsNavProvider =
    NotifierProvider<SettingsNavNotifier, SettingsNavState>(
      SettingsNavNotifier.new,
    );

class SettingsNavNotifier extends Notifier<SettingsNavState> {
  @override
  SettingsNavState build() => const SettingsNavState();

  void enter() => state = const SettingsNavState();

  bool up() {
    if (state.learning || state.pairing) return false;
    if (state.onContent) {
      final selectable = state.category.selectableRowIndexes;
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
    if (state.learning || state.pairing) return false;
    if (state.onContent) {
      final selectable = state.category.selectableRowIndexes;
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
    if (state.learning || state.pairing || state.onContent) return false;
    final selectable = state.category.selectableRowIndexes;
    if (selectable.isEmpty) return false;
    state = state.copyWith(onContent: true, rowIndex: selectable.first);
    return true;
  }

  bool backToSidebar() {
    if (state.learning || state.pairing || !state.onContent) return false;
    state = state.copyWith(onContent: false);
    return true;
  }

  void nextCategory() {
    if (state.learning || state.pairing) return;
    _selectCategory((state.categoryIndex + 1) % kSettingsSchema.length);
  }

  void previousCategory() {
    if (state.learning || state.pairing) return;
    final len = kSettingsSchema.length;
    _selectCategory((state.categoryIndex - 1 + len) % len);
  }

  void _selectCategory(int categoryIndex) {
    final selectable = kSettingsSchema[categoryIndex].selectableRowIndexes;
    state = state.copyWith(
      categoryIndex: categoryIndex,
      rowIndex: selectable.isEmpty ? 0 : selectable.first,
      onContent: state.onContent && selectable.isNotEmpty,
    );
  }

  void setLearning(bool v) => state = state.copyWith(learning: v);

  void setPairingPin(String? pin) => state = pin == null
      ? state.copyWith(clearPairingPin: true)
      : state.copyWith(pairingPin: pin);
}

/// Valeurs dynamiques pour l'écran de réglages.
/// Filtré par .select() : ignore les modifications des autres réglages.
final settingsViewProvider = Provider<SettingsView>((ref) {
  final strings = ref.watch(stringsProvider);
  final rawGuide = ref.watch(settingsProvider.select((s) => s.guideBinding));
  final gamepadCount = ref.watch(gamepadCountProvider);

  Binding guideBinding;
  try {
    guideBinding = Binding.decode(rawGuide);
  } catch (e) {
    developer.log(
      'Invalid guide binding in settingsViewProvider: "$rawGuide"',
      name: 'SettingsView',
    );
    guideBinding = Binding.defaultGuide;
  }

  final moonlight = ref.watch(moonlightSettingsProvider).value;
  final games = ref.watch(gameExecutablesProvider);

  return SettingsView(
    guideBinding: guideBinding,
    gamepadCount: gamepadCount,
    moonlightHost:
        moonlight?.selectedHost?.name ?? strings.text('Not configured'),
    moonlightProfile:
        moonlight?.selectedProfile.label ?? strings.text('Loading…'),
    moonlightApplication:
        moonlight?.selectedApplication ?? strings.text('Loading…'),
    streamProfile: moonlight?.selectedProfile,
    detectedGames: switch (games) {
      _ when games.isLoading => strings.text('Scanning…'),
      AsyncError(error: GameLibraryException(:final message)) => strings.text(
        message,
      ),
      AsyncError() => strings.text('Unavailable'),
      _ => strings.gameCount(games.value?.length ?? 0),
    },
    windowsGames: ref.watch(gameLibraryPortProvider).windowsGamesLabel,
  );
});
