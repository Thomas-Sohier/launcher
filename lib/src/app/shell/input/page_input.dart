// Keys of the full-screen pages reached from the dock or the Guide: Settings
// and Controllers. B (or the page's own exit) leaves through [ShellRoutes].

import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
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

    if (nav.pairing) return;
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
              // SettingsActions owns persistence, Moonlight and learning side effects.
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

/// Settings → Games → Game folders: the list of folders and its browser.
class GameFoldersInput extends ShellInput {
  GameFoldersInput(super.ref);

  void handle(NavKey key, GameFoldersPanel panel) {
    final notifier = ref.read(gameFoldersPanelProvider.notifier);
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
      default:
        break;
    }
  }

  void _activate(GameFoldersPanel panel) {
    final notifier = ref.read(gameFoldersPanelProvider.notifier);
    final folders = ref.read(settingsProvider).gameFolders;
    switch (panel) {
      case GameFoldersList():
        sfx(SoundEffect.select);
        switch (panel.selectedFolder(folders)) {
          case final folder?:
            // The cursor stays on the row that slides up into the gap.
            notifier.show(panel.selected.clamp(0, folders.length - 1));
            run(ref.read(settingsActionsProvider).removeGameFolder(folder));
          case null:
            run(notifier.browse(null));
        }
      case GameFolderBrowser(loading: true):
        sfx(SoundEffect.boundary);
      case GameFolderBrowser(:final selectedImage?):
        sfx(SoundEffect.select);
        run(_pickPicture(selectedImage));
      case GameFolderBrowser(:final selectedFolder?):
        sfx(SoundEffect.select);
        run(notifier.browse(selectedFolder));
      case GameFolderBrowser(:final path?):
        sfx(SoundEffect.select);
        run(_add(path));
      case GameFolderBrowser():
        sfx(SoundEffect.boundary);
    }
  }

  /// Saves [folder], then goes back to the list with the cursor on it.
  Future<void> _add(String folder) async {
    await ref.read(settingsActionsProvider).addGameFolder(folder);
    final folders = ref.read(settingsProvider).gameFolders;
    ref
        .read(gameFoldersPanelProvider.notifier)
        .show(folders.indexOf(folder) + 1);
  }

  /// Saves the picture picked in Settings › Profile, then closes the browser:
  /// the row behind it now shows its name.
  Future<void> _pickPicture(String picture) async {
    await ref.read(settingsActionsProvider).setAvatarPicture(picture);
    ref.read(gameFoldersPanelProvider.notifier).hide();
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
