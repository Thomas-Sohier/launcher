// Keys of the full-screen pages reached from the dock or the Guide: Settings
// and Controllers. B (or the page's own exit) leaves through [ShellRoutes].

import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/catalog/application/manual_application.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';

class SettingsInput extends ShellInput {
  SettingsInput(super.ref, this._routes) : _browser = FileBrowserInput(ref);

  final ShellRoutes _routes;
  final FileBrowserInput _browser;

  void handle(NavKey key) {
    final nav = ref.read(settingsNavProvider);
    final notifier = ref.read(settingsNavProvider.notifier);

    // The file browser sits above the page and owns every key.
    if (ref.read(filePanelProvider) case final panel?) {
      return _browser.handle(key, panel);
    }

    if (nav.editValue case final value?) return _edit(key, nav, value);

    if (nav.learning) {
      // En apprentissage, l'Isolate capture les touches; B annule
      if (key == NavKey.b) {
        sfx(SoundEffect.back);
        input.cancelLearn();
        notifier.setLearning(learning: false);
      }
      return;
    }

    switch (key) {
      case NavKey.up:
        cursor(moved: notifier.up());
      case NavKey.down:
        cursor(moved: notifier.down());
      case NavKey.left:
        // On a sub-page, B goes back; left stays on the page.
        if (nav.subPage != null) {
          sfx(SoundEffect.boundary);
        } else {
          cursor(moved: notifier.backToSidebar());
        }
      case NavKey.right:
        cursor(moved: notifier.intoContent());
      case NavKey.l2:
        cursor(moved: notifier.pageUp());
      case NavKey.r2:
        cursor(moved: notifier.pageDown());
      case NavKey.l:
      case NavKey.minus:
        sfx(SoundEffect.section);
        notifier.previousCategory();
      case NavKey.r:
      case NavKey.plus:
        sfx(SoundEffect.section);
        notifier.nextCategory();
      case NavKey.a:
        if (!nav.onContent) {
          sfx(
            notifier.intoContent() ? SoundEffect.select : SoundEffect.boundary,
          );
          return;
        }
        switch (nav.subPage) {
          case ApplicationSubPage(:final id):
            _activateApplicationRow(id, kApplicationRows[nav.rowIndex]);
          case GameFoldersSubPage():
            _activateFolderRow(nav.rowIndex);
          case null when nav.category.listsApplications:
            _activateApplicationList(nav.rowIndex);
          case null:
            _activateRow(nav.row);
        }
      case NavKey.y:
        if (nav.subPage case ApplicationSubPage(:final id)) {
          _clear(id, kApplicationRows[nav.rowIndex]);
        } else if (nav.onContent) {
          _help(nav.row);
        }
      case NavKey.x:
        if (nav.row?.option case final option?
            when nav.onContent &&
                !option.isMissing(ref.read(missingEnhancementsProvider))) {
          sfx(SoundEffect.select);
          run(ref.read(settingsActionsProvider).toggleQuickPin(option));
        }
      case NavKey.b:
        sfx(SoundEffect.back);
        if (nav.subPage != null) {
          notifier.closeSubPage();
        } else if (nav.onContent) {
          notifier.backToSidebar();
        } else {
          _routes.leaveSettings();
        }
      default:
        break;
    }
  }

  void _activateRow(RowDef? row) {
    if (row?.editor case final editor?) {
      sfx(SoundEffect.select);
      ref
          .read(settingsNavProvider.notifier)
          .startEditing(editor.position(ref.read(settingsProvider)));
      return;
    }
    if (row?.opensHelp(ref.read(missingEnhancementsProvider)) ?? false) {
      return _help(row);
    }
    if (row?.option case final option?) {
      sfx(SoundEffect.select);
      run(ref.read(settingsActionsProvider).toggleOption(option));
      return;
    }
    switch (row?.action) {
      // "Connected controllers" leads to the Controllers page: the row's
      // action is a route change, so the shell owns it.
      case SettingsRowAction.openControllers:
        sfx(SoundEffect.select);
        _routes.openControllers();
      case final action?:
        sfx(SoundEffect.select);
        // SettingsActions owns persistence and learning side effects.
        run(ref.read(settingsActionsProvider).execute(action));
      case null:
        sfx(SoundEffect.boundary);
    }
  }

  void _help(RowDef? row) {
    if (row == null) return;
    final help = rowHelp(row, ref.read(missingEnhancementsProvider));
    if (help == null) return;
    sfx(SoundEffect.menuOpen);
    modal.show(help);
  }

  /// Row 0 adds an application, the others open theirs.
  void _activateApplicationList(int index) {
    sfx(SoundEffect.select);
    if (index == 0) {
      run(ref.read(filePanelProvider.notifier).open(FolderPicker.application));
      return;
    }
    final entry = ref
        .read(configProvider)
        .value
        ?.allEntries
        .elementAtOrNull(index - 1);
    if (entry != null) {
      ref.read(settingsNavProvider.notifier).openApplication(entry.id);
    }
  }

  /// Row 0 adds a game folder, the others ask before forgetting theirs.
  void _activateFolderRow(int index) {
    sfx(SoundEffect.select);
    if (index == 0) {
      run(ref.read(filePanelProvider.notifier).open(FolderPicker.gameFolder));
      return;
    }
    final folder = ref
        .read(settingsProvider)
        .gameFolders
        .elementAtOrNull(index - 1);
    if (folder != null) {
      modal.show(
        RemoveConfirmState(RemoveTarget.gameFolder, folder, name: folder),
      );
    }
  }

  void _activateApplicationRow(String id, ApplicationRowDef row) {
    final entry = ref.read(configProvider).value?.entryById(id);
    if (entry == null) return;
    final actions = ref.read(settingsActionsProvider);
    sfx(SoundEffect.select);
    switch (row.kind) {
      case ApplicationRowKind.text:
        run(actions.editApplicationText(id, row));
      case ApplicationRowKind.browse:
        run(
          ref.read(filePanelProvider.notifier).open(switch (row.field) {
            ApplicationField.image => FolderPicker.applicationImage,
            ApplicationField.workingFolder => FolderPicker.applicationFolder,
            _ => FolderPicker.applicationFile,
          }, target: id),
        );
      case ApplicationRowKind.choice:
        ref
            .read(settingsNavProvider.notifier)
            .startEditing(row.editor!.position(entry));
      case ApplicationRowKind.toggle:
        run(actions.toggleApplicationFullscreen(id));
      case ApplicationRowKind.remove:
        modal.show(
          RemoveConfirmState(RemoveTarget.application, id, name: entry.title),
        );
    }
  }

  /// Y empties an optional value.
  void _clear(String id, ApplicationRowDef row) {
    final entry = ref.read(configProvider).value?.entryById(id);
    final canClear = row.canClear;
    if (entry == null || canClear == null) return;
    if (!canClear(entry)) return sfx(SoundEffect.boundary);
    sfx(SoundEffect.select);
    run(ref.read(settingsActionsProvider).clearApplicationValue(id, row.field));
  }

  /// A row holds the focus: ←/→ move the value by a step, L/R by a large one
  /// (numbers only), A saves it and B puts the saved value back.
  void _edit(NavKey key, SettingsNavState nav, int value) {
    final notifier = ref.read(settingsNavProvider.notifier);
    switch (key) {
      case NavKey.left:
        cursor(moved: notifier.adjust(-1));
      case NavKey.right:
        cursor(moved: notifier.adjust(1));
      case NavKey.l:
      case NavKey.minus:
        cursor(moved: notifier.adjust(-1, large: true));
      case NavKey.r:
      case NavKey.plus:
        cursor(moved: notifier.adjust(1, large: true));
      case NavKey.a:
        sfx(SoundEffect.select);
        notifier.stopEditing();
        final actions = ref.read(settingsActionsProvider);
        if (nav.subPage case ApplicationSubPage(:final id)) {
          run(
            actions.saveApplicationEdit(
              id,
              kApplicationRows[nav.rowIndex],
              value,
            ),
          );
        } else if (nav.row case final row?) {
          run(actions.saveEdit(row, value));
        }
      case NavKey.b:
        sfx(SoundEffect.back);
        notifier.stopEditing();
      default:
        sfx(SoundEffect.boundary);
    }
  }
}

/// The file browser of Settings.
class FileBrowserInput extends ShellInput {
  FileBrowserInput(super.ref);

  void handle(NavKey key, FilePanel panel) {
    final notifier = ref.read(filePanelProvider.notifier);
    switch (key) {
      case NavKey.up:
        cursor(moved: notifier.move(-1));
      case NavKey.down:
        cursor(moved: notifier.move(1));
      case NavKey.a:
        _activate(panel);
      case NavKey.b:
        sfx(SoundEffect.back);
        notifier.back();
      case NavKey.y:
        sfx(SoundEffect.select);
        notifier.toggleHidden();
      default:
        break;
    }
  }

  void _activate(FilePanel panel) {
    final notifier = ref.read(filePanelProvider.notifier);
    switch (panel) {
      case FilePanel(loading: true):
        sfx(SoundEffect.boundary);
      case FilePanel(:final selectedFile?):
        sfx(SoundEffect.select);
        run(_pick(selectedFile, panel));
      case FilePanel(:final selectedFolder?):
        sfx(SoundEffect.select);
        run(notifier.browse(selectedFolder));
      case FilePanel(:final path?):
        sfx(SoundEffect.select);
        run(_pick(path, panel));
      case FilePanel():
        sfx(SoundEffect.boundary);
    }
  }

  /// Closes the browser and saves what it picked; after an addition the
  /// cursor lands on the new row of the list.
  Future<void> _pick(String path, FilePanel panel) async {
    final actions = ref.read(settingsActionsProvider);
    final nav = ref.read(settingsNavProvider.notifier);
    ref.read(filePanelProvider.notifier).hide();
    switch (panel.picker) {
      case FolderPicker.gameFolder:
        await actions.addGameFolder(path);
        final at = ref.read(settingsProvider).gameFolders.indexOf(path);
        if (ref.read(settingsNavProvider).subPage is GameFoldersSubPage) {
          nav.moveTo(at + 1);
        }
      case FolderPicker.application:
        await actions.addApplication(path);
        final state = ref.read(settingsNavProvider);
        final entries = ref.read(configProvider).value?.allEntries ?? const [];
        final at = entries.indexWhere((e) => e.id == manualEntryId(path));
        if (state.subPage == null && state.category.listsApplications) {
          nav.moveTo(at + 1);
        }
      case FolderPicker.applicationFile:
        await actions.replaceApplicationFile(panel.target!, path);
      case FolderPicker.applicationImage:
        await actions.changeApplication(
          panel.target!,
          (e) => e.copyWith(icon: path),
        );
      case FolderPicker.applicationFolder:
        await actions.changeApplication(
          panel.target!,
          (e) => e.copyWith(cwd: path),
        );
      case FolderPicker.avatar:
        await actions.setAvatarPicture(path);
    }
  }
}

class ControllersInput extends ShellInput {
  ControllersInput(super.ref, this._routes);

  final ShellRoutes _routes;

  void handle(NavKey key) {
    final nav = ref.read(controllersNavigationProvider.notifier);
    final navigation = ref.read(controllersNavigationProvider);
    switch (key) {
      case NavKey.up:
        cursor(moved: nav.up());
      case NavKey.down:
        cursor(moved: nav.down());
      case NavKey.a:
        if (ref.read(controllersDevicesProvider).isEmpty) {
          sfx(SoundEffect.boundary);
          say('No controllers detected.');
        } else if (navigation.testingDevicePath != null && !input.canLearn) {
          sfx(SoundEffect.boundary);
          error(strings.cannotLearnGuide);
        } else if (navigation.testingDevicePath != null) {
          // A is the primary action in the diagnostic panel.
          sfx(SoundEffect.select);
          nav.startGuideLearning();
          input.learnNext();
        } else {
          sfx(SoundEffect.select);
          nav.startTest();
        }
      case NavKey.b:
        if (navigation.learningGuide) {
          _cancelGuideLearning();
        } else if (navigation.testingDevicePath != null) {
          // B is intentionally left available to the raw input diagnostic.
          // Select (minus) is the explicit close action in test mode.
          break;
        } else {
          sfx(SoundEffect.back);
          _routes.leaveControllers();
        }
      case NavKey.minus:
        if (navigation.learningGuide) {
          _cancelGuideLearning();
        } else if (navigation.testingDevicePath != null) {
          sfx(SoundEffect.back);
          nav.stopTest();
        }
      case NavKey.x:
        sfx(SoundEffect.select);
        try {
          input.rescan();
        } catch (exception) {
          ref.read(controllersErrorProvider.notifier).report(exception);
        }
      default:
        break;
    }
  }

  void _cancelGuideLearning() {
    sfx(SoundEffect.back);
    input.cancelLearn();
    ref.read(controllersNavigationProvider.notifier).stopGuideLearning();
  }
}
