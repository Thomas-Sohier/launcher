// Keys of the full-screen pages reached from the dock or the Guide: Settings
// and Controllers. B (or the page's own exit) leaves through [ShellRoutes].

import 'package:launcher_input/launcher_input.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/catalog/application/manual_application.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/games/application/game_folders_panel_provider.dart';
import 'package:switch_launcher/src/features/games/models/game_folders_panel.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

class SettingsInput extends ShellInput {
  SettingsInput(super.ref, this._routes) : _gameFolders = GameFoldersInput(ref);

  final ShellRoutes _routes;
  final GameFoldersInput _gameFolders;

  void handle(NavKey key) {
    final nav = ref.read(settingsNavProvider);
    final notifier = ref.read(settingsNavProvider.notifier);

    // The game-folders panel sits above the page and owns every key.
    if (ref.read(gameFoldersPanelProvider) case final panel?) {
      return _gameFolders.handle(key, panel);
    }

    if (nav.editValue case final value?) return _edit(key, nav, value);

    if (nav.learning) {
      // En apprentissage, l'Isolate capture les touches; B annule
      if (key == NavKey.b) {
        sfx(SoundEffect.back);
        input.cancelLearn();
        notifier.setLearning(false);
      }
      return;
    }

    switch (key) {
      case NavKey.up:
        cursor(notifier.up());
      case NavKey.down:
        cursor(notifier.down());
      case NavKey.left:
        cursor(notifier.backToSidebar());
      case NavKey.right:
        cursor(notifier.intoContent());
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
        } else if (nav.row.stepper case final stepper?) {
          sfx(SoundEffect.select);
          notifier.startEditing(stepper.read(ref.read(settingsProvider)));
        } else {
          switch (nav.row.action) {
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
      case NavKey.b:
        sfx(SoundEffect.back);
        if (nav.onContent) {
          notifier.backToSidebar();
        } else {
          _routes.leaveSettings();
        }
      default:
        break;
    }
  }

  /// A numeric row holds the focus: ←/→ move the value by a step, L/R by a
  /// large one, A saves it and B puts the saved value back.
  void _edit(NavKey key, SettingsNavState nav, int value) {
    final notifier = ref.read(settingsNavProvider.notifier);
    switch (key) {
      case NavKey.left:
        cursor(notifier.adjust(-1));
      case NavKey.right:
        cursor(notifier.adjust(1));
      case NavKey.l:
      case NavKey.minus:
        cursor(notifier.adjust(-1, large: true));
      case NavKey.r:
      case NavKey.plus:
        cursor(notifier.adjust(1, large: true));
      case NavKey.a:
        sfx(SoundEffect.select);
        notifier.stopEditing();
        run(ref.read(settingsActionsProvider).saveStepper(nav.row, value));
      case NavKey.b:
        sfx(SoundEffect.back);
        notifier.stopEditing();
      default:
        sfx(SoundEffect.boundary);
    }
  }
}

/// Settings → Games → Game folders and Settings → Applications: the list and
/// its browser.
class GameFoldersInput extends ShellInput {
  GameFoldersInput(super.ref);

  void handle(NavKey key, GameFoldersPanel panel) {
    final notifier = ref.read(gameFoldersPanelProvider.notifier);
    if (panel is ApplicationEditor) return _edit(key, panel);
    switch (key) {
      case NavKey.up:
        cursor(notifier.move(-1));
      case NavKey.down:
        cursor(notifier.move(1));
      case NavKey.a:
        _activate(panel);
      case NavKey.b:
        sfx(SoundEffect.back);
        notifier.back();
      case NavKey.y when panel is GameFolderBrowser:
        sfx(SoundEffect.select);
        notifier.toggleHidden();
      default:
        break;
    }
  }

  void _activate(GameFoldersPanel panel) {
    final notifier = ref.read(gameFoldersPanelProvider.notifier);
    final items = notifier.items;
    switch (panel) {
      case GameFoldersList(:final picker):
        sfx(SoundEffect.select);
        switch (panel.selectedFolder(items)) {
          case final item? when picker == FolderPicker.application:
            notifier.edit(item);
          case final item?:
            // The cursor stays on the row that slides up into the gap.
            notifier.show(panel.selected.clamp(0, items.length - 1), picker);
            run(ref.read(settingsActionsProvider).removeGameFolder(item));
          case null:
            run(notifier.browse(null));
        }
      case GameFolderBrowser(loading: true):
        sfx(SoundEffect.boundary);
      case GameFolderBrowser(:final selectedFile?, :final picker):
        sfx(SoundEffect.select);
        run(_pick(selectedFile, picker));
      case GameFolderBrowser(:final selectedFolder?):
        sfx(SoundEffect.select);
        run(notifier.browse(selectedFolder));
      case GameFolderBrowser(:final path?, :final picker):
        sfx(SoundEffect.select);
        run(_pick(path, picker));
      case GameFolderBrowser():
        sfx(SoundEffect.boundary);
      case ApplicationEditor():
        break; // handled by _edit
    }
  }

  /// The editor of an added application: ↑/↓ rows, A acts, ←/→ cycles the
  /// options, Y drops the image, B back to the list.
  void _edit(NavKey key, ApplicationEditor editor) {
    final notifier = ref.read(gameFoldersPanelProvider.notifier);
    final actions = ref.read(settingsActionsProvider);
    final id = editor.id;
    final entry = ref.read(configProvider).value?.entryById(id);
    if (entry == null) {
      notifier.show(0, FolderPicker.application);
      return;
    }
    Future<void> update(MenuEntry Function(MenuEntry) change) =>
        actions.updateApplication(
          id,
          change,
          strings.labelled('Application updated', entry.title),
        );
    void cycle(int step) {
      sfx(SoundEffect.move);
      switch (editor.field) {
        case ApplicationField.profile:
          const all = AppProfile.values;
          final next = all[(all.indexOf(entry.profile) + step) % all.length];
          run(update((e) => e.copyWith(profile: next)));
        case ApplicationField.fullscreen:
          run(update((e) => e.copyWith(fullscreen: !e.fullscreen)));
        default:
          sfx(SoundEffect.boundary);
      }
    }

    switch (key) {
      case NavKey.up:
        cursor(notifier.move(-1));
      case NavKey.down:
        cursor(notifier.move(1));
      case NavKey.left:
        cycle(-1 + AppProfile.values.length);
      case NavKey.right:
        cycle(1);
      case NavKey.b:
        sfx(SoundEffect.back);
        notifier.back();
      case NavKey.y when editor.field == ApplicationField.image:
        if (entry.icon == null) return sfx(SoundEffect.boundary);
        sfx(SoundEffect.select);
        run(update((e) => e.copyWith(clearIcon: true)));
      case NavKey.a:
        switch (editor.field) {
          case ApplicationField.file:
            sfx(SoundEffect.select);
            notifier.browseFor(FolderPicker.applicationFile);
          case ApplicationField.image:
            sfx(SoundEffect.select);
            notifier.browseFor(FolderPicker.applicationImage);
          case ApplicationField.profile || ApplicationField.fullscreen:
            cycle(1);
          case ApplicationField.remove:
            sfx(SoundEffect.select);
            final index = notifier.items.indexOf(id);
            run(actions.removeApplication(id));
            notifier.show(
              index.clamp(0, notifier.items.length),
              FolderPicker.application,
            );
        }
      default:
        break;
    }
  }

  /// Saves what the browser picked: a game folder or an application, then
  /// back to its list with the cursor on it; a profile picture, then closes
  /// the browser — the row behind it now shows its name.
  Future<void> _pick(String path, FolderPicker picker) async {
    final actions = ref.read(settingsActionsProvider);
    final notifier = ref.read(gameFoldersPanelProvider.notifier);
    switch (picker) {
      case FolderPicker.gameFolder:
        await actions.addGameFolder(path);
        notifier.show(notifier.items.indexOf(path) + 1);
      case FolderPicker.application:
        await actions.addApplication(path);
        notifier.show(notifier.items.indexOf(manualEntryId(path)) + 1, picker);
      case FolderPicker.applicationFile:
        final id = notifier.editing!;
        await actions.replaceApplicationFile(id, path);
        notifier.edit(id, ApplicationField.file.index);
      case FolderPicker.applicationImage:
        final id = notifier.editing!;
        await actions.updateApplication(
          id,
          (e) => e.copyWith(icon: path),
          strings.labelled('Image', p.basename(path)),
        );
        notifier.edit(id, ApplicationField.image.index);
      case FolderPicker.avatar:
        await actions.setAvatarPicture(path);
        notifier.hide();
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
        cursor(nav.up());
      case NavKey.down:
        cursor(nav.down());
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
