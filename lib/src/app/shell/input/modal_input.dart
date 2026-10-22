// Keys of the modals in the shared slot: Power, tile Options and the
// close-session prompt. A modal owns every key while it is up.

import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/features/power/models/power_menu_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/providers/power_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// The dock's Power menu (§5.1), also opened from the Guide.
class PowerMenuInput extends ShellInput {
  PowerMenuInput(super.ref);

  void handle(NavKey key, PowerMenuState menu) {
    switch (key) {
      case NavKey.up:
        modal.show(menu.moved(-1));
        sfx(SoundEffect.move);
      case NavKey.down:
        modal.show(menu.moved(1));
        sfx(SoundEffect.move);
      case NavKey.a:
        if (menu.selected.needsConfirmation) {
          sfx(SoundEffect.select);
          modal.show(PowerConfirmState(menu.selected));
        } else {
          run(_execute(menu));
        }
      case NavKey.b:
        sfx(SoundEffect.back);
        modal.hide();
      default:
        break;
    }
  }

  /// The "restart / power off?" prompt: B cancels, A runs the action only when
  /// the confirm row is the selected one.
  void handleConfirm(NavKey key, PowerConfirmState confirm) {
    switch (key) {
      case NavKey.up:
      case NavKey.down:
        modal.show(confirm.moved(key == NavKey.down ? 1 : -1));
        sfx(SoundEffect.move);
      case NavKey.a:
        if (confirm.selected == PowerConfirmChoice.confirm) {
          run(_execute(PowerMenuState(confirm.action)));
        } else {
          sfx(SoundEffect.back);
          modal.hide();
        }
      case NavKey.b:
        sfx(SoundEffect.back);
        modal.hide();
      default:
        break;
    }
  }

  Future<void> _execute(PowerMenuState menu) async {
    modal.hide();
    sfx(SoundEffect.select);
    try {
      await ref.read(powerPortProvider).execute(menu.selected);
    } catch (error) {
      toast(strings.labelled('Could not run the power action', error));
    }
  }
}

/// The Options menu of a tile (X, §5.2).
class OptionsMenuInput extends ShellInput {
  OptionsMenuInput(super.ref);

  void handle(NavKey key, OptionsMenuState menu) {
    if (menu.detailsVisible) {
      // Read-only panel: either face button returns to the row list.
      if (key == NavKey.a || key == NavKey.b) {
        sfx(SoundEffect.back);
        modal.show(menu.copyWith(detailsVisible: false));
      }
      return;
    }

    switch (key) {
      case NavKey.up:
        modal.show(menu.moved(-1));
        sfx(SoundEffect.move);
      case NavKey.down:
        modal.show(menu.moved(1));
        sfx(SoundEffect.move);
      case NavKey.a:
        run(_runRow(menu));
      case NavKey.b:
        sfx(SoundEffect.menuClose);
        modal.hide();
      default:
        break;
    }
  }

  Future<void> _runRow(OptionsMenuState menu) async {
    switch (menu.selected) {
      case OptionsRow.details:
        sfx(SoundEffect.select);
        modal.show(menu.copyWith(detailsVisible: true));
      case OptionsRow.remove:
        sfx(SoundEffect.select);
        modal.hide();
        await ref.read(settingsActionsProvider).removeFromList(menu.node.id);
      case OptionsRow.close:
        sfx(SoundEffect.menuClose);
        modal.hide();
        await lifecycle?.closeActive();
    }
  }
}

/// "Close the running software?", asked before another application replaces
/// the retained one.
class SessionSwitchInput extends ShellInput {
  SessionSwitchInput(super.ref);

  void handle(NavKey key, SessionSwitchState prompt) {
    switch (key) {
      case NavKey.up:
        modal.show(prompt.moved(-1));
        sfx(SoundEffect.move);
      case NavKey.down:
        modal.show(prompt.moved(1));
        sfx(SoundEffect.move);
      case NavKey.a:
        modal.hide();
        switch (prompt.selected) {
          case SessionSwitchChoice.cancel:
            sfx(SoundEffect.menuClose);
          case SessionSwitchChoice.close:
            run(_switchTo(prompt.target));
        }
      case NavKey.b:
        sfx(SoundEffect.menuClose);
        modal.hide();
      default:
        break;
    }
  }

  /// Closes the retained session, then starts [target]. A close that did not
  /// go through (busy lifecycle, failed teardown) leaves the session in place
  /// and says so rather than starting nothing silently.
  Future<void> _switchTo(CatalogApplication target) async {
    final ctrl = lifecycle;
    if (ctrl == null) return;
    sfx(SoundEffect.select);
    await ctrl.closeActive();
    if (ctrl.hasActive) {
      say(
        'The running software could not be closed.',
        severity: ToastSeverity.error,
      );
      return;
    }
    sfx(SoundEffect.launch);
    await ctrl.launch(target);
  }
}
