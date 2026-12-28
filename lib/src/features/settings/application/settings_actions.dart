// Actions métier de l'écran Settings. Le shell ne fait que router l'intention.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/features/catalog/application/installed_applications.dart';
import 'package:switch_launcher/src/features/catalog/application/manual_application.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_editor.dart';
import 'package:switch_launcher/src/features/diagnostics/application/rescue_port.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_actions.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/power/models/sleep_timer_state.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/settings/application/connection_actions.dart';
import 'package:switch_launcher/src/features/settings/application/library_summary_provider.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/application/settings_saver.dart';
import 'package:switch_launcher/src/features/settings/models/overscan_calibration_state.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_provider.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/features/update/models/app_update.dart';
import 'package:switch_launcher/src/features/update/models/release_notes_state.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/app_source_providers.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/diagnostics_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/power_providers.dart';
import 'package:switch_launcher/src/providers/update_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

part 'settings_actions_library.dart';
part 'settings_actions_system.dart';

final settingsActionsProvider = Provider<SettingsActions>(SettingsActions.new);

/// Exécute les intentions d'une ligne Settings et centralise leurs erreurs.
/// Cette façade est volontairement indépendante du routage du shell.

abstract class _SettingsActionsBase {
  const _SettingsActionsBase(this.ref);
  final Ref ref;

  InputService get _input => ref.read(inputServiceProvider);
  AppStrings get _strings => ref.read(stringsProvider);
  SettingsNavNotifier get _nav => ref.read(settingsNavProvider.notifier);
  ConnectionActions get _connections => ref.read(connectionActionsProvider);
  void _toast(String text) => ref.read(toastProvider.notifier).show(text);

  /// A failure: the pill wears the danger colour instead of the accent.
  /// Translated message of a [GameLibraryException], else the raw error.
  Object _detail(Object error) =>
      error is GameLibraryException ? _strings.text(error.message) : error;

  void _fail(String text) => ref.read(toastProvider.notifier).error(text);

  /// Shows an English message, translated when the UI is in French.
  void _say(String english) => _toast(_strings.text(english));

  Future<bool> _save(Settings settings, String confirmation) =>
      ref.read(settingsSaverProvider).save(settings, confirmation);

  Future<void> _saveSections(
    List<MenuSection> Function(List<MenuSection> sections) change,
    String confirmation,
  ) async {
    try {
      await ref.read(configProvider.notifier).saveSections(change);
      _toast(confirmation);
    } catch (error) {
      _fail(_strings.labelled('Could not save setting', error));
    }
  }
}

/// Exécute les intentions d'une ligne Settings et centralise leurs erreurs.
/// Cette façade est volontairement indépendante du routage du shell.
class SettingsActions extends _SettingsActionsBase
    with _SettingsActionsSystem, _SettingsActionsLibrary {
  SettingsActions(super.ref);

  Future<void> execute(SettingsRowAction action) async {
    switch (action) {
      case SettingsRowAction.editUserName:
        await _editUserName();
      case SettingsRowAction.reassignGuide:
        if (!_input.canLearn) return _fail(_strings.cannotLearnGuide);
        _input.learnNext();
        ref.read(settingsNavProvider.notifier).startLearning();
      case SettingsRowAction.toggleChargeLimit:
        await _toggleChargeLimit();
      case SettingsRowAction.openControllers:
      case SettingsRowAction.openGameConfig:
        // Leaving Settings is the shell's business: `SettingsInput` routes this
        // intent instead of running a side effect here.
        break;
      case SettingsRowAction.toggleWifi:
        await _connections.switchRadio(QuickRow.wifi);
      case SettingsRowAction.toggleBluetooth:
        await _connections.switchRadio(QuickRow.bluetooth);
      case SettingsRowAction.toggleAirplane:
        await _connections.switchRadio(QuickRow.airplane);
      case SettingsRowAction.scanWifi:
        await _connections.searchNetworks();
      case SettingsRowAction.importTunnel:
        await _connections.pickTunnelFile();
      case SettingsRowAction.importTunnelFromPhone:
        _connections.showPhoneCode();
      case SettingsRowAction.toggleNightMode:
        await _flip(SystemToggle.nightMode);
      case SettingsRowAction.toggleMicrophoneMute:
        await _flip(SystemToggle.microphone);
      case SettingsRowAction.toggleHdr:
        await _flip(SystemToggle.hdr);
      case SettingsRowAction.toggleTouchpad:
        await _flipSensor(PadSensor.touchpad);
      case SettingsRowAction.toggleGyroscope:
        await _flipSensor(PadSensor.gyroscope);
      case SettingsRowAction.openWifiNetworks:
        _nav.openConnections(ConnectionList.wifi);
        await _connections.refreshNetworks();
      case SettingsRowAction.openBluetoothDevices:
        _nav.openConnections(ConnectionList.bluetooth);
      case SettingsRowAction.openWireGuard:
        _nav.openConnections(ConnectionList.wireGuard);
      case SettingsRowAction.pickAvatarPicture:
        unawaited(
          ref.read(filePanelProvider.notifier).open(FolderPicker.avatar),
        );
      case SettingsRowAction.openActivityStats:
        _nav.openActivityStats();
      case SettingsRowAction.manageGameFolders:
        ref.read(settingsNavProvider.notifier).openGameFolders();
      case SettingsRowAction.addGameFolder:
        unawaited(
          ref.read(filePanelProvider.notifier).open(FolderPicker.gameFolder),
        );
      case SettingsRowAction.rescanLibrary:
        await _rescanLibrary();
      case SettingsRowAction.checkOrInstallUpdate:
        await _checkOrInstallUpdate();
      case SettingsRowAction.openLogs:
        _nav.openLogs();
      case SettingsRowAction.openSystemHealth:
        _nav.openHealth();
      case SettingsRowAction.resetController:
        await _resetController();
      case SettingsRowAction.restartWifi:
        await _connections.restartWifi();
      case SettingsRowAction.forceStopSteam:
        await _forceStopSteam();
      case SettingsRowAction.exportConfigBackup:
        await _exportConfigBackup();
      case SettingsRowAction.resetInterface:
        ref
            .read(modalProvider.notifier)
            .show(
              const RemoveConfirmState(
                RemoveTarget.interfaceSettings,
                '',
                name: '',
              ),
            );
      case SettingsRowAction.calibrateOverscan:
        final current = ref
            .read(settingsProvider)
            .home
            .overscanSafeAreaFraction;
        ref
            .read(modalProvider.notifier)
            .show(
              OverscanCalibrationState(
                initialFraction: current,
                fraction: current,
              ),
            );
    }
  }

  /// Settings › System › Reset: the look of the launcher goes back to its
  /// defaults. Games, sources, favourites, hidden tiles, profile, buttons,
  /// power and language are kept, as the confirmation says.
  Future<void> resetInterface() => _save(
    interfaceDefaults(ref.read(settingsProvider)),
    _strings.text('Launcher settings reset'),
  );

  static Settings interfaceDefaults(Settings current) {
    const defaults = Settings();
    return current.copyWith(
      home: defaults.home.copyWith(
        hiddenEntryIds: current.home.hiddenEntryIds,
        favoriteEntries: current.home.favoriteEntries,
      ),
      statusBar: defaults.statusBar,
      sound: defaults.sound.copyWith(device: current.sound.device),
      accent: defaults.accent,
      uiScale: defaults.uiScale,
      animations: defaults.animations,
      quickPins: defaults.quickPins,
      quickMenuComplete: defaults.quickMenuComplete,
    );
  }
}
