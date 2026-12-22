// Touch and pointer routing: what a tap means on the surface that owns it.

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/app/shell/input/quick_menu_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/app/shell/input/text_entry_input.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/close_game_state.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/features/power/models/power_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/switch_game_state.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/remove_confirm_state.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_controller_port.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

class TouchRouter extends ShellInput {
  TouchRouter(
    super.ref, {
    required this.navigate,
    required this.mode,
    required this.isTransitioning,
    required this.isHomeBlocked,
    required this.quickMenu,
    required this.textEntry,
  });

  /// The shell's key entry point: a tap on a drawn button is that key.
  final void Function(NavKey key) navigate;
  final ShellMode Function() mode;

  /// The shell's gates, shared with the gamepad routing.
  final bool Function(LifecycleControllerPort? lifecycle) isTransitioning;
  final bool Function(LifecycleControllerPort? lifecycle, Object? overlay)
  isHomeBlocked;
  final QuickMenuInput quickMenu;
  final TextEntryInput textEntry;

  /// Touch screen and pointer (`launcher_ui`). A drawn button is its key; an
  /// item is selected by a first tap, and a tap on the selection is A, as on
  /// the console. Same gates as [navigate]: the surface that would own a key
  /// owns the touch.
  void touch(TouchTarget target) {
    switch (target) {
      case TouchKey(:final key):
        navigate(key);
      // A tap on a key of the virtual keyboard types it, without selecting
      // it first.
      case TouchItem(
        area: TouchArea.keyboard,
        value: (final int row, final int column),
      ):
        textEntry.tap(row, column);
      // Nothing behind the keyboard reacts while it is open.
      case TouchItem() when ref.read(textEntryProvider) != null:
        break;
      case final TouchItem item:
        switch (_select(item)) {
          case true:
            sfx(SoundEffect.move);
          case false:
            navigate(NavKey.a);
          case null:
            break;
        }
    }
  }

  /// True: the selection moved to [item]. False: [item] already was the
  /// selection. Null: nothing on screen owns it (stale frame, busy surface).
  bool? _select(TouchItem item) {
    final lifecycle = this.lifecycle;
    if (isTransitioning(lifecycle)) {
      return null;
    }
    final value = item.value;
    final modal = ref.read(modalProvider);
    if (modal != null) {
      if (item.area != TouchArea.choice) return null;
      if (value is QuickSegment) {
        quickMenu.selectProfile(value.profile);
        return null;
      }
      final LauncherModal? next = switch ((modal, value)) {
        (final QuickMenuState m, final QuickItem row) => m.at(row),
        (PowerMenuState(), final PowerAction action) => PowerMenuState(action),
        (final PowerConfirmState c, final PowerConfirmChoice choice) =>
          PowerConfirmState(c.action, selected: choice),
        (final OptionsMenuState m, final OptionsRow row)
            when !m.detailsVisible && m.rows.contains(row) =>
          m.copyWith(selected: row),
        (final SessionSwitchState s, final SessionSwitchChoice choice) =>
          s.copyWith(selected: choice),
        (final SwitchGameState s, final int index)
            when index < s.candidates.length =>
          s.at(index),
        (CloseGameState(), final CloseGameChoice choice) => CloseGameState(
          choice,
        ),
        (final RemoveConfirmState s, final RemoveChoice choice) => s.at(choice),
        _ => null,
      };
      if (next == null) return null;
      if (next == modal) return false;
      ref.read(modalProvider.notifier).show(next);
      return true;
    }
    final overlay = ref.read(overlayProvider);
    if (mode() == ShellMode.home && overlay != null) {
      if (value is! OverlayChoice) return null;
      if (value == overlay) return false;
      ref.read(overlayProvider.notifier).show(value);
      return true;
    }
    if (isHomeBlocked(lifecycle, null)) {
      return null;
    }
    if (value is! int) return null;
    switch ((mode(), item.area)) {
      case (ShellMode.home, TouchArea.tile):
        final focus = ref.read(focusProvider);
        if (focus.isTilesRegion && focus.tileIndex == value) return false;
        return ref.read(focusProvider.notifier).selectTile(value) ? true : null;
      case (ShellMode.home, TouchArea.dock):
        final focus = ref.read(focusProvider);
        if (focus.isDockRegion && focus.dockIndex == value) return false;
        return ref.read(focusProvider.notifier).selectDock(value) ? true : null;
      case (ShellMode.settings, TouchArea.settingsCategory):
        final nav = ref.read(settingsNavProvider);
        if (!nav.onContent && nav.categoryIndex == value) return false;
        return ref.read(settingsNavProvider.notifier).selectCategory(value)
            ? true
            : null;
      case (ShellMode.settings, TouchArea.settingsRow):
        final nav = ref.read(settingsNavProvider);
        if (nav.onContent && nav.rowIndex == value) return false;
        return ref.read(settingsNavProvider.notifier).selectRow(value)
            ? true
            : null;
      default:
        return null;
    }
  }
}
