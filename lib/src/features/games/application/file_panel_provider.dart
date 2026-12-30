// UI state of the file browser of Settings, or `null` while it is closed. The
// shell routes the keys here and persists what was picked; the panel only
// lists. It picks game folders, the profile picture, the applications to add
// and the file, image or working folder of one ([FolderPicker]).

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/games/application/file_browser_port.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

final filePanelProvider = NotifierProvider<FilePanelNotifier, FilePanel?>(
  FilePanelNotifier.new,
);

class FilePanelNotifier extends Notifier<FilePanel?> {
  FileBrowserPort get _browser => ref.read(fileBrowserPortProvider);

  /// Bumped by every navigation, so a slow listing that lands after the
  /// player moved on is dropped instead of yanking the panel back.
  int _request = 0;

  /// What the browser is picking, and for which application.
  FolderPicker _picker = FolderPicker.gameFolder;
  String? _target;
  bool _showHidden = false;

  @override
  FilePanel? build() => null;

  /// Opens the browser at the roots to pick what [picker] says, for the
  /// application [target] when it is one of its values.
  Future<void> open(FolderPicker picker, {String? target}) {
    state = null;
    _picker = picker;
    _target = target;
    return browse(null);
  }

  void hide() {
    _request++;
    state = null;
  }

  /// Moves the cursor; `false` against either end.
  bool move(int delta) {
    final panel = state;
    if (panel == null || delta == 0) return false;
    final next = panel.selected + delta;
    if (next < 0 || next >= panel.rowCount) return false;
    state = panel.copyWith(selected: next);
    return true;
  }

  /// Moves the cursor directly to [index]; `false` while loading, out of
  /// range, or already there.
  bool select(int index) {
    final panel = state;
    if (panel == null ||
        panel.loading ||
        index < 0 ||
        index >= panel.rowCount) {
      return false;
    }
    if (panel.selected == index) return false;
    state = panel.copyWith(selected: index);
    return true;
  }

  /// A jump of [step] rows, stopping on the last one of that side.
  bool page(int direction, {int step = 5}) {
    final panel = state;
    if (panel == null || panel.rowCount == 0) return false;
    final next = (panel.selected + direction * step).clamp(
      0,
      panel.rowCount - 1,
    );
    return move(next - panel.selected);
  }

  /// Y in the browser: lists dot-folders too, or hides them again; the
  /// cursor stays on the folder it was on.
  void toggleHidden() {
    final panel = state;
    if (panel == null || panel.loading) return;
    _showHidden = !_showHidden;
    unawaited(browse(panel.path, focus: panel.selectedFolder));
  }

  /// Lists [folder] in the browser, or the roots when it is `null`. The
  /// cursor lands on [focus] when it is listed: the folder just left.
  Future<void> browse(String? folder, {String? focus}) async {
    final request = ++_request;
    final library = _browser;
    final current = state;
    if (current != null) state = current.copyWith(loading: true);
    try {
      final roots = current != null
          ? current.roots
          : _picker == FolderPicker.application ||
                _picker == FolderPicker.applicationFile
          ? await library.applicationRoots()
          : await library.roots();
      final folders = folder == null
          ? roots
          : await library.subfolders(folder, hidden: _showHidden);
      // A folder picker never reads files: a deep folder full of images must
      // not slow down adding a game folder.
      final files = folder == null
          ? const <String>[]
          : switch (_picker) {
              FolderPicker.gameFolder ||
              FolderPicker.applicationFolder => const <String>[],
              FolderPicker.avatar ||
              FolderPicker.applicationImage => await library.images(folder),
              FolderPicker.application || FolderPicker.applicationFile =>
                await library.applications(folder),
              FolderPicker.wireGuardConfig => await library.wireGuardConfigs(
                folder,
              ),
            };
      if (!ref.mounted || request != _request) return;
      final index = focus == null ? -1 : folders.indexOf(focus);
      state = FilePanel(
        roots: roots,
        path: folder,
        folders: folders,
        files: files,
        picker: _picker,
        target: _target,
        showHidden: _showHidden,
        selected: index < 0
            ? 0
            : folder == null
            ? index
            : index + files.length + (_picker.picksFile ? 0 : 1),
      );
    } catch (error) {
      if (!ref.mounted || request != _request) return;
      state = current;
      final strings = ref.read(stringsProvider);
      ref
          .read(toastProvider.notifier)
          .error(strings.labelled('Could not open the folder', error));
    }
  }

  /// B: one folder up, then the roots, then closed.
  void back() {
    switch (state) {
      case FilePanel(:final path?, :final roots):
        final parent = roots.contains(path) ? null : p.dirname(path);
        unawaited(browse(parent, focus: path));
      case FilePanel():
        hide();
      case null:
        break;
    }
  }
}
