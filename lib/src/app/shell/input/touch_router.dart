// Touch and pointer routing: what a tap means on the surface that owns it.

import 'package:launcher_audio/launcher_audio.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_network/launcher_network.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/app/shell/input/game_config_input.dart';
import 'package:switch_launcher/src/app/shell/input/quick_menu_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/app/shell/input/text_entry_input.dart';
import 'package:switch_launcher/src/app/shell/input_surface.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/controllers/models/controllers_touch.dart';
import 'package:switch_launcher/src/features/diagnostics/application/log_viewer_provider.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_touch.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/close_game_state.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/features/power/models/power_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_exit_confirm_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/switch_game_state.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/application_filter.dart';
import 'package:switch_launcher/src/features/settings/models/application_schema.dart';
import 'package:switch_launcher/src/features/settings/models/phone_import_state.dart';
import 'package:switch_launcher/src/features/settings/models/remove_confirm_state.dart';
import 'package:switch_launcher/src/features/settings/models/settings_nav_state.dart';
import 'package:switch_launcher/src/features/settings/models/settings_row_touch.dart';
import 'package:switch_launcher/src/features/settings/models/wifi_band_state.dart';
import 'package:switch_launcher/src/features/settings/models/wifi_page.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

class TouchRouter extends ShellInput {
  TouchRouter(
    super.ref, {
    required this.navigate,
    required this.surface,
    required this.quickMenu,
    required this.textEntry,
    required this.gameConfig,
  });

  /// The shell's key entry point: a tap on a drawn button is that key.
  final void Function(NavKey key) navigate;

  /// The shell's gate, shared with the gamepad routing.
  final ActiveInputSurface Function() surface;
  final QuickMenuInput quickMenu;
  final TextEntryInput textEntry;
  final GameConfigInput gameConfig;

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
      case final TouchItem item:
        switch (_select(surface(), item)) {
          case _TouchAction.selected:
            sfx(SoundEffect.move);
          case _TouchAction.activate || _TouchAction.selectAndActivate:
            navigate(NavKey.a);
          case _TouchAction.ignore:
            break;
        }
    }
  }

  _TouchAction _select(ActiveInputSurface surface, TouchItem item) =>
      switch (surface) {
        // Nothing behind the virtual keyboard reacts while it is open.
        TransitioningSurface() || TextEntrySurface() => _TouchAction.ignore,
        ModalSurface(:final modal) => _selectModal(modal, item),
        // A launch does not hold the finger: A would be dropped anyway.
        LaunchSurface(:final beneath) => _selectPage(beneath, item),
        PageSurface() => _selectPage(surface, item),
      };

  _TouchAction _selectPage(PageSurface page, TouchItem item) => switch (page) {
    BlockedByAppSurface() => _TouchAction.ignore,
    GuideOverlaySurface(:final choice) => _selectGuide(choice, item.value),
    RouteSurface(:final mode) => _selectRoute(mode, item),
  };

  _TouchAction _selectModal(LauncherModal modal, TouchItem item) {
    final value = item.value;
    if (item.area != TouchArea.choice) return _TouchAction.ignore;
    if (value is QuickTouch) {
      quickMenu.touch(value);
      return _TouchAction.ignore;
    }
    if (modal is QuickMenuState && value is QuickMenuTab) {
      quickMenu.switchTab(value);
      return _TouchAction.ignore;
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
      (final SessionExitConfirmState s, final SessionExitChoice choice) =>
        s.copyWith(selected: choice),
      (final SwitchGameState s, final int index)
          when index < s.candidates.length =>
        s.at(index),
      (CloseGameState(), final CloseGameChoice choice) => CloseGameState(
        choice,
      ),
      (final RemoveConfirmState s, final RemoveChoice choice) => s.at(choice),
      (final WifiBandState s, final WifiBand band)
          when s.choices.contains(band) =>
        s.at(band),
      (final TunnelConfirmState s, final TunnelChoice choice) => s.at(choice),
      _ => null,
    };
    if (next == null) return _TouchAction.ignore;
    final isInstantQuickRow =
        modal is QuickMenuState &&
        value is QuickItem &&
        isQuickInstantItem(value);
    if (next == modal) return _TouchAction.activate;
    ref.read(modalProvider.notifier).show(next);
    return isInstantQuickRow
        ? _TouchAction.selectAndActivate
        : _TouchAction.selected;
  }

  _TouchAction _selectGuide(OverlayChoice selected, Object value) {
    if (value is! OverlayChoice) return _TouchAction.ignore;
    if (value == selected) return _TouchAction.activate;
    ref.read(overlayProvider.notifier).show(value);
    return _TouchAction.selected;
  }

  _TouchAction _selectRoute(ShellMode mode, TouchItem item) {
    final value = item.value;
    // While the file browser sits over Settings, it owns every touch: clicks
    // on the sidebar, underlying rows or embedded game config are ignored.
    if (mode == ShellMode.settings) {
      if (ref.read(filePanelProvider) case final panel?) {
        if (item.area != TouchArea.filePanel ||
            value is! int ||
            panel.loading ||
            value < 0 ||
            value >= panel.rowCount) {
          return _TouchAction.ignore;
        }
        if (panel.selected == value) return _TouchAction.activate;
        return ref.read(filePanelProvider.notifier).select(value)
            ? _TouchAction.selected
            : _TouchAction.ignore;
      }
    }
    if (value is GameConfigTouch) {
      if (mode == ShellMode.settings &&
          !ref.read(settingsNavProvider.notifier).focusGameConfig()) {
        return _TouchAction.ignore;
      }
      gameConfig.touch(value);
      return _TouchAction.ignore;
    }
    if (value case ControllersTouch(:final index, :final key)
        when mode == ShellMode.controllers &&
            item.area == TouchArea.controllers) {
      // One tap acts, on the entry it hits.
      ref.read(controllersNavigationProvider.notifier).select(index);
      if (key != null) navigate(key);
      return _TouchAction.ignore;
    }
    if (mode == ShellMode.settings && item.area == TouchArea.settingsRow) {
      final nav = ref.read(settingsNavProvider);
      if (nav.subPage is LogViewerSubPage && value is int) {
        ref.read(logViewerProvider.notifier).selectIndex(value);
        return _TouchAction.ignore;
      }
      if (value is ApplicationFilter) {
        if (nav.activity is! Browsing) return _TouchAction.ignore;
        sfx(SoundEffect.section);
        ref.read(applicationFilterProvider.notifier).show(value);
        return _TouchAction.ignore;
      }
      if (value case RemoveFolderTouch(:final folder)) {
        if (nav.activity is! Browsing) return _TouchAction.ignore;
        sfx(SoundEffect.select);
        ref.read(settingsActionsProvider).askRemoveGameFolder(folder);
        return _TouchAction.ignore;
      }
      if (value case SettingsRowTouch(:final row, :final key)) {
        if (nav.activity is Browsing &&
            (nav.rowIndex == row ||
                ref.read(settingsNavProvider.notifier).selectRow(row))) {
          navigate(key);
        }
        return _TouchAction.ignore;
      }
    }
    if (value is! int) return _TouchAction.ignore;
    switch ((mode, item.area)) {
      case (ShellMode.home, TouchArea.tile):
        final focus = ref.read(focusProvider);
        if (focus.isTilesRegion && focus.tileIndex == value) {
          return _TouchAction.activate;
        }
        return ref.read(focusProvider.notifier).selectTile(value)
            ? _TouchAction.selected
            : _TouchAction.ignore;
      case (ShellMode.home, TouchArea.dock):
        final focus = ref.read(focusProvider);
        if (focus.isDockRegion && focus.dockIndex == value) {
          return _TouchAction.activate;
        }
        return ref.read(focusProvider.notifier).selectDock(value)
            ? _TouchAction.selected
            : _TouchAction.ignore;
      case (ShellMode.home, TouchArea.section):
        // One tap shows the section, as L and R do.
        if (ref.read(focusProvider.notifier).selectSection(value)) {
          sfx(SoundEffect.section);
        }
        return _TouchAction.ignore;
      case (ShellMode.settings, TouchArea.settingsCategory):
        final nav = ref.read(settingsNavProvider);
        if (nav.activity is! Browsing) return _TouchAction.ignore;
        if (nav.onContent &&
            nav.categoryIndex == value &&
            nav.subPage == null) {
          return _TouchAction.ignore;
        }
        if (!nav.onContent && nav.categoryIndex == value) {
          return _TouchAction.activate;
        }
        return ref.read(settingsNavProvider.notifier).selectCategory(value)
            ? _TouchAction.selectAndActivate
            : _TouchAction.ignore;
      case (ShellMode.settings, TouchArea.settingsRow):
        final nav = ref.read(settingsNavProvider);
        if (nav.rowIndex == value) return _TouchAction.activate;
        if (!ref.read(settingsNavProvider.notifier).selectRow(value)) {
          return _TouchAction.ignore;
        }
        // A switch is flipped by the tap that reaches it.
        final isSwitch = switch (nav.subPage) {
          ApplicationSubPage() =>
            kApplicationRows[value].kind == ApplicationRowKind.toggle,
          CatalogApplicationSubPage() =>
            value == CatalogAppField.favorite.index ||
                value == CatalogAppField.hidden.index,
          WifiNetworkSubPage(:final ssid) => switch (ref
              .read(wifiPageProvider(ssid))
              ?.items
              .elementAtOrNull(value)) {
            WifiPageItem.stays || WifiPageItem.autoConnect => true,
            _ => false,
          },
          _ => ref.read(settingsNavProvider).row?.isSwitch ?? false,
        };
        return isSwitch
            ? _TouchAction.selectAndActivate
            : _TouchAction.selected;
      default:
        return _TouchAction.ignore;
    }
  }
}

enum _TouchAction { selected, activate, selectAndActivate, ignore }
