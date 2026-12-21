// UI state of the game-folders panel of Settings: which list is up and which
// row is highlighted, or `null` while the panel is closed. The shell routes
// the keys here; adding or removing a folder is persisted by SettingsActions.
//
// The same browser also picks the profile picture (Settings › Profile ›
// Image…) and the applications to add (Settings › Applications), in the file
// modes of [FolderPicker]: the panel only lists, the caller persists what was
// picked.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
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

  /// The rows of the list under the "Add…" row, as persisted: the game
  /// folders, or the ids of the applications added.
  List<String> get items => _picker.isApplication
      ? [
          for (final entry
              in ref.read(configProvider).value?.allEntries ??
                  const <MenuEntry>[])
            entry.id,
        ]
      : ref.read(settingsProvider).gameFolders;

  /// Bumped by every navigation, so a slow listing that lands after the
  /// player moved on is dropped instead of yanking the panel back.
  int _request = 0;

  /// What the browser is picking; irrelevant to [GameFoldersList].
  FolderPicker _picker = FolderPicker.gameFolder;
  bool _showHidden = false;

  /// The application whose editor opened the browser.
  String? _editing;
  String? get editing => _editing;

  @override
  GameFoldersPanel? build() => null;

  /// The list of configured folders (or of added applications), cursor on
  /// [selected].
  void show([int selected = 0, FolderPicker picker = FolderPicker.gameFolder]) {
    _request++;
    _picker = picker;
    state = GameFoldersList(selected.clamp(0, items.length), picker);
  }

  /// The editor of the added application [id], cursor on [selected].
  void edit(String id, [int selected = 0]) {
    _request++;
    _editing = id;
    _picker = FolderPicker.application;
    state = ApplicationEditor(id, selected);
  }

  /// From the editor: the browser that picks the new file or image.
  void browseFor(FolderPicker picker) {
    _picker = picker;
    state = null;
    unawaited(browse(null));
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
    if (next < 0 || next >= panel.rowCount(items)) return false;
    state = switch (panel) {
      GameFoldersList(:final picker) => GameFoldersList(next, picker),
      GameFolderBrowser() => panel.copyWith(selected: next),
      ApplicationEditor(:final id) => ApplicationEditor(id, next),
    };
    return true;
  }

  /// Y in the browser: lists dot-folders too, or hides them again; the
  /// cursor stays on the folder it was on.
  void toggleHidden() {
    final panel = state;
    if (panel is! GameFolderBrowser || panel.loading) return;
    _showHidden = !_showHidden;
    unawaited(browse(panel.path, focus: panel.selectedFolder));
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
          : _picker == FolderPicker.application ||
                _picker == FolderPicker.applicationFile
          ? await _library.applicationRoots()
          : await _library.roots();
      final folders = folder == null
          ? roots
          : await _library.subfolders(folder, hidden: _showHidden);
      // The game-folder picker never reads files: a deep folder full of
      // images must not slow down adding a game folder.
      final files = folder == null
          ? const <String>[]
          : switch (_picker) {
              FolderPicker.gameFolder => const <String>[],
              FolderPicker.avatar ||
              FolderPicker.applicationImage => await _library.images(folder),
              FolderPicker.application || FolderPicker.applicationFile =>
                await _library.applications(folder),
            };
      if (request != _request) return;
      final index = focus == null ? -1 : folders.indexOf(focus);
      state = GameFolderBrowser(
        roots: roots,
        path: folder,
        folders: folders,
        files: files,
        picker: _picker,
        showHidden: _showHidden,
        selected: index < 0
            ? 0
            : folder == null
            ? index
            : index + files.length + (_picker.picksFile ? 0 : 1),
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
        // A picture picker opened from a row has no list underneath; the
        // pickers of the editor go back to it.
        switch (_picker) {
          case FolderPicker.avatar:
            hide();
          case FolderPicker.applicationFile:
            edit(_editing!, ApplicationField.file.index);
          case FolderPicker.applicationImage:
            edit(_editing!, ApplicationField.image.index);
          case FolderPicker.gameFolder || FolderPicker.application:
            show(0, _picker);
        }
      case ApplicationEditor(:final id):
        show(items.indexOf(id) + 1, FolderPicker.application);
      case GameFoldersList():
        hide();
      case null:
        break;
    }
  }
}
