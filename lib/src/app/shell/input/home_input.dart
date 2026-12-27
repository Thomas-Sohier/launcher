// Keys of the home surface (§5.2): tile row or folder grid, and the dock.

import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/desktop_mode/application/desktop_mode_port.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/power/models/power_menu_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_exit_confirm_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/providers/big_picture_providers.dart';
import 'package:switch_launcher/src/providers/desktop_mode_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

class HomeInput extends ShellInput {
  HomeInput(super.ref, this._routes, {required this.toggleQuickMenu});

  final ShellRoutes _routes;

  /// The dock's Quick menu button does what the console's button does.
  final void Function() toggleQuickMenu;

  // Horodatage pour éviter les doubles déclenchements involontaires (debounce bouton A)
  /// On the monotonic clock; null = the next press always counts.
  Duration? _lastConfirm;
  static const _confirmCooldown = Duration(milliseconds: 300);

  /// Lets the first A after a page change through the debounce.
  void resetConfirm() => _lastConfirm = null;

  void handle(NavKey key) {
    final focus = ref.read(focusProvider.notifier);
    switch (key) {
      case NavKey.left:
        cursor(moved: focus.left());
      case NavKey.right:
        cursor(moved: focus.right());
      case NavKey.up:
        cursor(moved: focus.up());
      case NavKey.down:
        cursor(moved: focus.down());
      case NavKey.l:
        section(
          changed: _inLibrary
              ? focus.cycleLibraryFilter(-1)
              : focus.previousSection(),
        );
      case NavKey.r:
        section(
          changed: _inLibrary
              ? focus.cycleLibraryFilter(1)
              : focus.nextSection(),
        );
      case NavKey.l2:
        cursor(moved: focus.pageUp());
      case NavKey.r2:
        cursor(moved: focus.pageDown());
      case NavKey.minus:
        if (_inLibrary) {
          run(_openLibrarySearch());
        } else if (focus.openLibrary()) {
          run(_openLibrarySearch(returnOnEmptyCancel: true));
        } else {
          section(changed: focus.previousSection());
        }
      case NavKey.plus:
        section(
          changed: _inLibrary ? focus.cycleLibrarySort() : focus.nextSection(),
        );
      case NavKey.a:
        _throttledConfirm();
      case NavKey.b:
        if (_inLibrary && ref.read(focusProvider).libraryQuery.isNotEmpty) {
          focus.setLibraryQuery('');
          sfx(SoundEffect.back);
        } else {
          sfx(focus.back() ? SoundEffect.back : SoundEffect.boundary);
        }
      case NavKey.x:
        _openOptions();
      case NavKey.y:
        _toggleFavourite();
      case NavKey.quickMenu:
      case NavKey.volumeUp:
      case NavKey.volumeDown:
      case NavKey.power:
      case NavKey.screenshot:
        break; // routed by the shell before the surface
    }
  }

  void _throttledConfirm() {
    final now = ref.read(monotonicClockProvider)();
    final last = _lastConfirm;
    if (last != null && now - last < _confirmCooldown) {
      return; // Anti-double-clic gamepad
    }
    _lastConfirm = now;
    _confirm();
  }

  void _confirm() {
    final focus = ref.read(focusProvider);
    if (focus.region != FocusRegion.tiles) {
      sfx(SoundEffect.select);
      _onDockAction(focus.selectedDock);
      return;
    }
    if (focus.selectedNode is CatalogFolder) {
      sfx(SoundEffect.select);
      ref.read(focusProvider.notifier).openSelectedFolder();
      return;
    }
    final entry = focus.selectedEntry;
    entry == null ? sfx(SoundEffect.boundary) : launch(entry);
  }

  /// Starts [entry] or resumes it, from its tile or its Options menu.
  void launch(CatalogApplication entry) {
    final ctrl = lifecycle;
    if (ctrl == null) {
      sfx(SoundEffect.boundary);
      say(
        'Cannot launch: Compositor unavailable.',
        severity: ToastSeverity.error,
      );
      return;
    }
    // Only one application runs at a time: the retained one resumes, any
    // other asks before the retained one is closed.
    if (ctrl.guideState == GuideSessionState.retained) {
      final running = ctrl.active?.entry;
      if (running == null) {
        sfx(SoundEffect.boundary);
      } else if (running.id == entry.id) {
        sfx(SoundEffect.menuClose);
        run(ctrl.returnToSession());
      } else {
        sfx(SoundEffect.menuOpen);
        modal.show(SessionSwitchState(running: running, target: entry));
      }
      return;
    }
    sfx(SoundEffect.launch);
    ctrl.launch(entry);
  }

  /// In the "All software" grid, L/R change its filter instead of the section.
  bool get _inLibrary =>
      ref.read(focusProvider).currentFolder is AllSoftwareFolder;

  Future<void> _openLibrarySearch({bool returnOnEmptyCancel = false}) async {
    final current = ref.read(focusProvider).libraryQuery;
    sfx(SoundEffect.menuOpen);
    final answer = await ref
        .read(textEntryProvider.notifier)
        .open(
          TextEntryRequest(
            title: strings.text('Search library'),
            initialText: current,
            placeholder: strings.text('Title'),
            maxLength: 48,
            allowEmpty: true,
          ),
        );
    if (answer == null) {
      if (returnOnEmptyCancel &&
          _inLibrary &&
          ref.read(focusProvider).libraryQuery.isEmpty) {
        ref.read(focusProvider.notifier).back();
      }
      return;
    }
    if (!ref.read(focusProvider.notifier).setLibraryQuery(answer)) return;
    sfx(SoundEffect.select);
  }

  void _onDockAction(DockAction action) {
    switch (action) {
      case DockAction.library:
        if (!ref.read(focusProvider.notifier).openLibrary()) {
          sfx(SoundEffect.boundary);
        }
      case DockAction.controllers:
        _routes.openControllers();
      case DockAction.settings:
        _routes.openSettings();
      case DockAction.bigPicture:
        final steam = ref.read(bigPictureProvider).value;
        if (steam != null) launch(steam);
      case DockAction.desktop:
        final ctrl = lifecycle;
        if (ctrl != null && ctrl.hasActive) {
          final running = ctrl.active?.entry;
          if (running != null) {
            sfx(SoundEffect.menuOpen);
            modal.show(
              SessionExitConfirmState(
                runningTitle: running.title,
                reason: SessionExitReason.desktopMode,
              ),
            );
            return;
          }
        }
        sfx(SoundEffect.select);
        run(_switchToDesktop());
      case DockAction.power:
        sfx(SoundEffect.menuOpen);
        modal.show(const PowerMenuState());
    }
  }

  /// steamos-manager ends this session (the launcher gets SIGTERM and gives
  /// the controller back) and opens the desktop.
  Future<void> _switchToDesktop() async {
    try {
      await ref.read(desktopModePortProvider).switchToDesktop();
    } on DesktopModeException catch (error) {
      this.error(strings.labelled('Could not switch to the desktop', error));
    }
  }

  /// X on a tile opens the Options menu. Folders have no options yet, so the
  /// key only bumps against the boundary there.
  void _openOptions() {
    final focus = ref.read(focusProvider);
    final node = focus.selectedNode;
    if (focus.region != FocusRegion.tiles || node is! CatalogApplication) {
      sfx(SoundEffect.boundary);
      return;
    }
    // Closing is only meaningful for the application that is actually running,
    // possibly kept on the home screen as a retained session.
    final runningId = lifecycle?.snapshot.applicationId;
    sfx(SoundEffect.menuOpen);
    modal.show(OptionsMenuState(node: node, canClose: runningId == node.id));
  }

  /// Y pins the selected tile into the favourites row, or unpins it. Folders
  /// and the dock have nothing to pin, so the key bumps there.
  void _toggleFavourite() {
    final focus = ref.read(focusProvider);
    final node = focus.selectedNode;
    if (focus.region != FocusRegion.tiles || node is! CatalogApplication) {
      sfx(SoundEffect.boundary);
      return;
    }
    sfx(SoundEffect.select);
    run(ref.read(settingsActionsProvider).toggleFavorite(node.id));
  }
}
