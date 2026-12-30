// Keys of the modals in the shared slot: Power, tile Options and the
// close-session prompt. A modal owns every key while it is up.

import 'package:launcher_audio/launcher_audio.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/artwork_search/application/artwork_search_provider.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_search_state.dart';
import 'package:switch_launcher/src/features/artwork_search/models/cover_actions_state.dart';
import 'package:switch_launcher/src/features/desktop_mode/application/desktop_mode_port.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/close_game_state.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/features/power/models/power_menu_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_exit_confirm_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/switch_game_state.dart';
import 'package:switch_launcher/src/features/settings/application/connection_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/models/application_schema.dart';
import 'package:switch_launcher/src/features/settings/models/phone_import_state.dart';
import 'package:switch_launcher/src/features/settings/models/remove_confirm_state.dart';
import 'package:switch_launcher/src/features/settings/models/wifi_band_state.dart';
import 'package:switch_launcher/src/features/update/models/release_notes_state.dart';
import 'package:switch_launcher/src/providers/desktop_mode_providers.dart';
import 'package:switch_launcher/src/providers/power_providers.dart';
import 'package:switch_launcher/src/providers/update_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// The dock's Power menu (§5.1).
class PowerMenuInput extends ShellInput {
  PowerMenuInput(super.ref);

  void handle(NavKey key, PowerMenuState menu) {
    switch (key) {
      case NavKey.up:
        moveModal(menu.moved(-1));
      case NavKey.down:
        moveModal(menu.moved(1));
      case NavKey.a:
        if (menu.selected.needsConfirmation) {
          sfx(SoundEffect.select);
          modal.show(PowerConfirmState(menu.selected));
        } else {
          run(_execute(menu));
        }
      case NavKey.b:
        closeModal(SoundEffect.back);
      default:
        sfx(SoundEffect.boundary);
    }
  }

  /// The "restart / power off?" prompt: B goes back to the menu, A runs the
  /// action only when the confirm row is the selected one.
  void handleConfirm(NavKey key, PowerConfirmState confirm) {
    switch (key) {
      case NavKey.up:
      case NavKey.down:
        moveModal(confirm.moved(key == NavKey.down ? 1 : -1));
      case NavKey.a:
        if (confirm.selected == PowerConfirmChoice.confirm) {
          run(_execute(PowerMenuState(confirm.action)));
        } else {
          _backToMenu(confirm);
        }
      case NavKey.b:
        _backToMenu(confirm);
      default:
        sfx(SoundEffect.boundary);
    }
  }

  /// On the action the prompt was about.
  void _backToMenu(PowerConfirmState confirm) {
    sfx(SoundEffect.back);
    modal.show(PowerMenuState(confirm.action));
  }

  Future<void> _execute(PowerMenuState menu) async {
    modal.hide();
    sfx(SoundEffect.select);
    try {
      await ref.read(powerPortProvider).execute(menu.selected);
    } catch (error) {
      this.error(strings.labelled('Could not run the power action', error));
    }
  }
}

/// Intermediate modal for "Cover & game info": search online, choose a local
/// image file, or reset a custom cover.
class CoverActionsInput extends ShellInput {
  CoverActionsInput(super.ref);

  void handle(NavKey key, CoverActionsState state) {
    switch (key) {
      case NavKey.up:
        moveModal(state.moved(-1));
      case NavKey.down:
        moveModal(state.moved(1));
      case NavKey.a:
        sfx(SoundEffect.select);
        switch (state.selected) {
          case CoverAction.searchOnline:
            ref.read(artworkSearchControllerProvider).open(state.target);
          case CoverAction.targetGame:
            modal.hide();
            run(
              ref
                  .read(artworkSearchControllerProvider)
                  .openWithCustomQuery(state.target),
            );
          case CoverAction.chooseLocalFile:
            modal.hide();
            final manualId = state.target.manualEntryId;
            if (manualId != null) {
              run(
                ref
                    .read(filePanelProvider.notifier)
                    .open(FolderPicker.applicationImage, target: manualId),
              );
            }
          case CoverAction.resetCover:
            modal.hide();
            final actions = ref.read(settingsActionsProvider);
            final manualId = state.target.manualEntryId;
            if (manualId != null) {
              run(
                actions.clearApplicationValue(manualId, ApplicationField.image),
              );
            } else {
              run(actions.clearCustomCover(state.target.catalogId));
            }
        }
      case NavKey.b:
        closeModal(SoundEffect.menuClose);
      default:
        sfx(SoundEffect.boundary);
    }
  }
}

/// Online cover search modal: arrows move across the cover grid, X edits the
/// query, A downloads and applies the focused cover, B closes.
class ArtworkSearchInput extends ShellInput {
  ArtworkSearchInput(super.ref);

  void handle(NavKey key, ArtworkSearchState state) {
    if (state.busy) {
      if (key == NavKey.b) {
        closeModal(SoundEffect.menuClose);
      } else {
        sfx(SoundEffect.boundary);
      }
      return;
    }
    switch (key) {
      case NavKey.left:
        moveModal(state.moveGrid(dCol: -1));
      case NavKey.right:
        moveModal(state.moveGrid(dCol: 1));
      case NavKey.up:
        moveModal(state.moveGrid(dRow: -1));
      case NavKey.down:
        moveModal(state.moveGrid(dRow: 1));
      case NavKey.x:
        sfx(SoundEffect.select);
        run(ref.read(artworkSearchControllerProvider).editQuery());
      case NavKey.a:
        if (state.selectedCandidate == null) {
          sfx(SoundEffect.boundary);
        } else {
          sfx(SoundEffect.select);
          run(ref.read(artworkSearchControllerProvider).applySelected());
        }
      case NavKey.b:
        closeModal(SoundEffect.menuClose);
      default:
        sfx(SoundEffect.boundary);
    }
  }
}

/// The Options menu of a tile (X, §5.2).
class OptionsMenuInput extends ShellInput {
  OptionsMenuInput(super.ref, this._routes, {required this.launch});

  final ShellRoutes _routes;

  /// Same as A on the tile: starts, resumes, or asks about the running one.
  final void Function(CatalogApplication entry) launch;

  void handle(NavKey key, OptionsMenuState menu) {
    if (menu.detailsVisible) {
      // Read-only panel: either face button returns to the row list.
      if (key == NavKey.a || key == NavKey.b) {
        sfx(SoundEffect.back);
        modal.show(menu.copyWith(detailsVisible: false));
      } else {
        sfx(SoundEffect.boundary);
      }
      return;
    }

    switch (key) {
      case NavKey.up:
        moveModal(menu.moved(-1));
      case NavKey.down:
        moveModal(menu.moved(1));
      case NavKey.a:
        run(_runRow(menu));
      case NavKey.b:
        closeModal(SoundEffect.menuClose);
      default:
        sfx(SoundEffect.boundary);
    }
  }

  Future<void> _runRow(OptionsMenuState menu) async {
    switch (menu.selected) {
      case OptionsRow.play:
        modal.hide();
        launch(menu.node);
      case OptionsRow.favorite:
        sfx(SoundEffect.select);
        await ref.read(settingsActionsProvider).toggleFavorite(menu.node.id);
      case OptionsRow.configure:
        sfx(SoundEffect.select);
        modal.hide();
        _routes.openGameConfig(game: menu.node);
      case OptionsRow.details:
        sfx(SoundEffect.select);
        modal.show(menu.copyWith(detailsVisible: true));
      case OptionsRow.remove:
        sfx(SoundEffect.select);
        modal.hide();
        await ref.read(settingsActionsProvider).removeFromList(menu.node.id);
      case OptionsRow.close:
        closeModal(SoundEffect.menuClose);
        await lifecycle?.closeActive();
    }
  }
}

/// The Guide's "switch game" list: A asks before closing the running one.
class SwitchGameInput extends ShellInput {
  SwitchGameInput(super.ref);

  void handle(NavKey key, SwitchGameState list) {
    switch (key) {
      case NavKey.up:
        moveModal(list.moved(-1));
      case NavKey.down:
        moveModal(list.moved(1));
      case NavKey.a:
        final running = lifecycle?.active?.entry;
        if (running == null) return closeModal(SoundEffect.back);
        sfx(SoundEffect.select);
        modal.show(
          SessionSwitchState(running: running, target: list.target, back: list),
        );
      case NavKey.b:
        closeModal(SoundEffect.menuClose);
      default:
        sfx(SoundEffect.boundary);
    }
  }
}

/// The Guide's "close the game?" confirmation.
class CloseGameInput extends ShellInput {
  CloseGameInput(super.ref);

  void handle(NavKey key, CloseGameState prompt) {
    switch (key) {
      case NavKey.up:
        moveModal(prompt.moved(-1));
      case NavKey.down:
        moveModal(prompt.moved(1));
      case NavKey.a:
        if (prompt.selected == CloseGameChoice.cancel) {
          return closeModal(SoundEffect.menuClose);
        }
        modal.hide();
        ref.read(overlayProvider.notifier).hide();
        sfx(SoundEffect.select);
        run(lifecycle?.closeActive());
      case NavKey.b:
        closeModal(SoundEffect.menuClose);
      default:
        sfx(SoundEffect.boundary);
    }
  }
}

/// Settings' "remove it?" prompt, for an application, a game folder or a
/// saved connection.
class RemoveConfirmInput extends ShellInput {
  RemoveConfirmInput(super.ref);

  void handle(NavKey key, RemoveConfirmState prompt) {
    switch (key) {
      case NavKey.up:
        moveModal(prompt.moved(-1));
      case NavKey.down:
        moveModal(prompt.moved(1));
      case NavKey.a:
        if (prompt.selected == RemoveChoice.cancel) {
          return closeModal(SoundEffect.back);
        }
        modal.hide();
        sfx(SoundEffect.select);
        final actions = ref.read(settingsActionsProvider);
        final connections = ref.read(connectionActionsProvider);
        run(switch (prompt.target) {
          RemoveTarget.application => actions.removeApplication(prompt.id),
          RemoveTarget.gameFolder => actions.removeGameFolder(prompt.id),
          RemoveTarget.wifiNetwork => connections.forgetNetwork(prompt.id),
          RemoveTarget.bluetoothDevice => connections.forgetDevice(prompt.id),
          RemoveTarget.wireGuardTunnel => connections.forgetTunnel(prompt.id),
          RemoveTarget.interfaceSettings => actions.resetInterface(),
        });
      case NavKey.b:
        closeModal(SoundEffect.back);
      default:
        sfx(SoundEffect.boundary);
    }
  }
}

/// The band of a saved Wi-Fi network.
class WifiBandInput extends ShellInput {
  WifiBandInput(super.ref);

  void handle(NavKey key, WifiBandState choice) {
    switch (key) {
      case NavKey.up:
        moveModal(choice.moved(-1));
      case NavKey.down:
        moveModal(choice.moved(1));
      case NavKey.a:
        modal.hide();
        sfx(SoundEffect.select);
        run(
          ref
              .read(connectionActionsProvider)
              .setWifiBand(choice.network, choice.selected),
        );
      case NavKey.b:
        closeModal(SoundEffect.back);
      default:
        sfx(SoundEffect.boundary);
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
        moveModal(prompt.moved(-1));
      case NavKey.down:
        moveModal(prompt.moved(1));
      case NavKey.a:
        switch (prompt.selected) {
          case SessionSwitchChoice.cancel:
            _cancel(prompt);
          case SessionSwitchChoice.close:
            modal.hide();
            run(_switchTo(prompt.target));
        }
      case NavKey.b:
        _cancel(prompt);
      default:
        sfx(SoundEffect.boundary);
    }
  }

  void _cancel(SessionSwitchState prompt) {
    sfx(SoundEffect.menuClose);
    final back = prompt.back;
    back == null ? modal.hide() : modal.show(back);
  }

  /// Closes the retained session, then starts [target]. A close that did not
  /// go through (busy lifecycle, failed teardown) leaves the session in place
  /// and says so rather than starting nothing silently.
  Future<void> _switchTo(CatalogApplication target) async {
    final ctrl = lifecycle;
    if (ctrl == null) return;
    sfx(SoundEffect.select);
    final closed = await ctrl.closeActive();
    if (!closed || ctrl.hasActive) {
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

/// "Close paused game before switching to desktop / restarting for update?"
class SessionExitConfirmInput extends ShellInput {
  SessionExitConfirmInput(super.ref);

  void handle(NavKey key, SessionExitConfirmState prompt) {
    switch (key) {
      case NavKey.up:
      case NavKey.down:
        moveModal(prompt.moved(key == NavKey.down ? 1 : -1));
      case NavKey.a:
        switch (prompt.selected) {
          case SessionExitChoice.cancel:
            _cancel(prompt);
          case SessionExitChoice.closeAndContinue:
            modal.hide();
            sfx(SoundEffect.select);
            run(_closeAndContinue(prompt.reason));
        }
      case NavKey.b:
        _cancel(prompt);
      default:
        sfx(SoundEffect.boundary);
    }
  }

  void _cancel(SessionExitConfirmState prompt) {
    sfx(SoundEffect.back);
    final back = prompt.back;
    back == null ? modal.hide() : modal.show(back);
  }

  Future<void> _closeAndContinue(SessionExitReason reason) async {
    final ctrl = lifecycle;
    if (ctrl != null && ctrl.hasActive) {
      final closed = await ctrl.closeActive();
      if (!ref.mounted) return;
      if (!closed || ctrl.hasActive) {
        say(
          'The running software could not be closed.',
          severity: ToastSeverity.error,
        );
        return;
      }
    }
    switch (reason) {
      case SessionExitReason.desktopMode:
        try {
          await ref.read(desktopModePortProvider).switchToDesktop();
        } on DesktopModeException catch (e) {
          if (ref.mounted) {
            error(strings.labelled('Could not switch to the desktop', e));
          }
        }
      case SessionExitReason.updateRestart:
        await ref.read(appUpdateProvider.notifier).installUpdate();
    }
  }
}

/// The notes of an update: A installs it, B leaves it for later.
class ReleaseNotesInput extends ShellInput {
  ReleaseNotesInput(super.ref);

  void handle(NavKey key, ReleaseNotesState notes) {
    switch (key) {
      case NavKey.up:
      case NavKey.down:
        final next = notes.scrolled(key == NavKey.down ? 1 : -1);
        cursor(moved: next.step != notes.step);
        modal.show(next);
      case NavKey.a:
        sfx(SoundEffect.select);
        // Installing restarts the session, which ends a running software.
        final running = lifecycle?.hasActive ?? false
            ? lifecycle?.active?.entry
            : null;
        if (running != null) {
          modal.show(
            SessionExitConfirmState(
              runningTitle: running.title,
              reason: SessionExitReason.updateRestart,
              back: notes,
            ),
          );
          return;
        }
        modal.hide();
        run(ref.read(appUpdateProvider.notifier).installUpdate());
      case NavKey.b:
        closeModal(SoundEffect.back);
      default:
        sfx(SoundEffect.boundary);
    }
  }
}

/// WireGuard import from a phone: B puts the code away; then "Add this
/// tunnel?", where A adds it only on the row that says so.
class PhoneImportInput extends ShellInput {
  PhoneImportInput(super.ref);

  void handle(NavKey key) {
    key == NavKey.b ? closeModal(SoundEffect.back) : sfx(SoundEffect.boundary);
  }

  void handleConfirm(NavKey key, TunnelConfirmState prompt) {
    switch (key) {
      case NavKey.up:
        moveModal(prompt.moved(-1));
      case NavKey.down:
        moveModal(prompt.moved(1));
      case NavKey.a:
        if (prompt.selected == TunnelChoice.cancel) {
          return closeModal(SoundEffect.back);
        }
        modal.hide();
        sfx(SoundEffect.select);
        run(ref.read(connectionActionsProvider).addTunnel(prompt.config));
      case NavKey.b:
        closeModal(SoundEffect.back);
      default:
        sfx(SoundEffect.boundary);
    }
  }
}
