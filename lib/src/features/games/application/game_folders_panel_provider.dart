// UI state of the game-folders panel of Settings: which list is up and which
// row is highlighted, or `null` while the panel is closed. The shell routes
// the keys here; adding or removing a folder is persisted by SettingsActions.
//
// The same browser also picks the profile picture (Settings › Profile ›
// Image…), in [FolderPicker.avatar] mode: the panel only lists, the caller
// persists what was picked.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/models/game_folders_panel.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

final gameFoldersPanelProvider =
    NotifierProvider<GameFoldersPanelNotifier, GameFoldersPanel?>(
      GameFoldersPanelNotifier.new,
    );

class GameFoldersPanelNotifier extends Notifier<GameFoldersPanel?> {
  GameLibraryPort get _library => ref.read(gameLibraryPortProvider);
  List<String> get _folders => ref.read(settingsProvider).gameFolders;

  /// Bumped by every navigation, so a slow listing that lands after the
  /// player moved on is dropped instead of yanking the panel back.
  int _request = 0;

  /// What the browser is picking; irrelevant to [GameFoldersList].
  FolderPicker _picker = FolderPicker.gameFolder;

  @override
  GameFoldersPanel? build() => null;

  /// The list of configured folders, cursor on [selected].
  void show([int selected = 0]) {
    _request++;
    _picker = FolderPicker.gameFolder;
    state = GameFoldersList(selected.clamp(0, _folders.length));
  }

  /// Opens the browser in picture mode, for Settings › Profile.
  void pickPicture() {
    _picker = FolderPicker.avatar;
    unawaited(browse(null));
  }

  void hide() {
    _request++;
    state = null;
  }

  /// Moves the cursor; `false` against either end.
  bool move(int delta) {
    final panel = state;
    if (panel == null) return false;
    final next = panel.selected + delta;
    if (next < 0 || next >= panel.rowCount(_folders)) return false;
    state = switch (panel) {
      GameFoldersList() => GameFoldersList(next),
      GameFolderBrowser() => panel.copyWith(selected: next),
    };
    return true;
  }

  /// Lists [folder] in the browser, or the roots when it is `null`. The
  /// cursor lands on [focus] when it is listed: the folder just left.
  Future<void> browse(String? folder, {String? focus}) async {
    final request = ++_request;
    final current = state;
    if (current is GameFolderBrowser) state = current.copyWith(loading: true);
    try {
      final roots = current is GameFolderBrowser
          ? current.roots
          : await _library.roots();
      final folders = folder == null
          ? roots
          : await _library.subfolders(folder);
      // The game-folder picker never reads pictures: a deep folder full of
      // images must not slow down adding a game folder.
      final images = folder == null || _picker != FolderPicker.avatar
          ? const <String>[]
          : await _library.images(folder);
      if (request != _request) return;
      final index = focus == null ? -1 : folders.indexOf(focus);
      state = GameFolderBrowser(
        roots: roots,
        path: folder,
        folders: folders,
        images: images,
        picker: _picker,
        selected: index < 0
            ? 0
            : folder == null
            ? index
            : index + images.length + (_picker == FolderPicker.avatar ? 0 : 1),
      );
    } catch (error) {
      if (request != _request) return;
      state = current;
      final strings = ref.read(stringsProvider);
      ref
          .read(toastProvider.notifier)
          .error(strings.labelled('Could not open the folder', error));
    }
  }

  /// B: one folder up, then the roots, then the list, then closed.
  void back() {
    switch (state) {
      case GameFolderBrowser(:final path?, :final roots):
        final parent = roots.contains(path) ? null : p.dirname(path);
        unawaited(browse(parent, focus: path));
      case GameFolderBrowser():
        // A picture picker opened from a row has no list underneath.
        if (_picker == FolderPicker.avatar) {
          hide();
        } else {
          show();
        }
      case GameFoldersList():
        hide();
      case null:
        break;
    }
  }
}
