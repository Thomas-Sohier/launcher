// Keys of the full-screen pages reached from the dock or the Guide: Settings
// and Controllers. B (or the page's own exit) leaves through [ShellRoutes].

import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';

class SettingsInput extends ShellInput {
  SettingsInput(super.ref, this._routes);

  final ShellRoutes _routes;

  void handle(NavKey key) {
    final nav = ref.read(settingsNavProvider);
    final notifier = ref.read(settingsNavProvider.notifier);

    if (nav.pairing) return;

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
        } else {
          switch (nav.row.action) {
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
