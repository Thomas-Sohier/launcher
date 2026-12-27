// Actions métier de l'écran Settings. Le shell ne fait que router l'intention.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/battery/application/charge_limit_port.dart';
import 'package:switch_launcher/src/features/catalog/application/installed_applications.dart';
import 'package:switch_launcher/src/features/catalog/application/manual_application.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_editor.dart';
import 'package:switch_launcher/src/features/diagnostics/application/rescue_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_actions.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/settings/application/connection_actions.dart';
import 'package:switch_launcher/src/features/settings/application/library_summary_provider.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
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
import 'package:switch_launcher/src/providers/update_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

final settingsActionsProvider = Provider<SettingsActions>(SettingsActions.new);

/// Exécute les intentions d'une ligne Settings et centralise leurs erreurs.
/// Cette façade est volontairement indépendante du routage du shell.
class SettingsActions {
  SettingsActions(this.ref);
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
    }
  }

  /// An available update shows its notes first; installing is done there.
  Future<void> _checkOrInstallUpdate() async {
    final update = switch (ref.read(appUpdateProvider)) {
      AppUpdateAvailable(:final update) => update,
      AppUpdateError(:final update) => update,
      _ => null,
    };
    if (update != null) {
      ref.read(modalProvider.notifier).show(ReleaseNotesState(update));
      return;
    }
    await ref.read(appUpdateProvider.notifier).checkOrInstall();
  }

  Future<void> _resetController() async {
    try {
      await ref.read(rescuePortProvider).resetController();
      if (ref.mounted) _say('Controller reset');
    } on RescueException catch (e) {
      if (ref.mounted) {
        _fail(
          _strings.labelled(
            'Could not reset controller',
            _strings.text(e.message),
          ),
        );
      }
    } on Object catch (e) {
      if (ref.mounted) {
        _fail(_strings.labelled('Could not reset controller', e));
      }
    }
  }

  Future<void> _forceStopSteam() async {
    try {
      final stopped = await ref.read(rescuePortProvider).forceStopSteam();
      if (!ref.mounted) return;
      _say(stopped ? 'Steam stopped' : 'Steam was not running');
    } on RescueException catch (e) {
      if (ref.mounted) {
        _fail(
          _strings.labelled('Could not stop Steam', _strings.text(e.message)),
        );
      }
    } on Object catch (e) {
      if (ref.mounted) {
        _fail(_strings.labelled('Could not stop Steam', e));
      }
    }
  }

  Future<void> _exportConfigBackup() async {
    try {
      final result = await ref.read(rescuePortProvider).exportConfigBackup();
      if (!ref.mounted) return;
      _toast(_strings.backupSaved(result.directoryName, result.fileCount));
    } on RescueException catch (e) {
      if (ref.mounted) {
        _fail(
          _strings.labelled(
            'Could not export backup',
            _strings.text(e.message),
          ),
        );
      }
    } on Object catch (e) {
      if (ref.mounted) {
        _fail(_strings.labelled('Could not export backup', e));
      }
    }
  }

  /// Flips the on/off setting of [row] and saves it.
  Future<void> toggle(RowDef row) async {
    final toggle = row.toggle;
    if (toggle == null) return;
    final settings = ref.read(settingsProvider);
    final on = !toggle.read(settings);
    await _save(
      toggle.apply(settings, on: on),
      _strings.labelled(row.displayLabel, _strings.text(on ? 'On' : 'Off')),
    );
  }

  /// The machine keeps this one, not the configuration.
  Future<void> _toggleChargeLimit() async {
    final strings = _strings;
    try {
      final on = await ref.read(chargeLimitProvider.notifier).toggle();
      if (on == null || !ref.mounted) return;
      _toast(strings.labelled('Charge limit', strings.text(on ? 'On' : 'Off')));
    } on ChargeLimitException catch (error) {
      if (ref.mounted) _fail(strings.text(error.message));
    }
  }

  /// Night mode, microphone: shared with the quick menu, kept by the machine.
  Future<void> _flip(SystemToggle toggle) async {
    try {
      await ref.read(systemTogglesProvider.notifier).flip(toggle);
    } on SystemToggleException catch (error) {
      if (ref.mounted) {
        _fail(
          _strings.labelled(
            'Could not change the setting',
            _strings.text(error.message),
          ),
        );
      }
    }
  }

  /// Touchpad, gyroscope: shared with the quick menu, remembered by the store.
  Future<void> _flipSensor(PadSensor sensor) async {
    try {
      await ref.read(padSensorsProvider.notifier).toggle(sensor);
    } on PadSensorsException catch (error) {
      if (ref.mounted) _fail(_strings.text(error.message));
    }
  }

  /// Sets a value the machine keeps, at [position] of the row's editor. The
  /// row itself shows it: only a failure is announced.
  Future<void> _saveMachine(MachineSetting setting, int position) async {
    try {
      switch (setting) {
        case MachineSetting.brightness:
          await ref
              .read(quickSettingsProvider.notifier)
              .setLevel(QuickRow.brightness, position / 100);
        case MachineSetting.volume:
          await ref
              .read(quickSettingsProvider.notifier)
              .setLevel(QuickRow.volume, position / 100);
        case MachineSetting.tunnel:
          await _connections.selectTunnel(position);
        case MachineSetting.audioOutput:
          final route = ref.read(audioRoutesProvider).elementAtOrNull(position);
          if (route == null || route.isDefault) return;
          final set = await ref
              .read(audioRoutesProvider.notifier)
              .setRoute(route.id);
          if (!set && ref.mounted) {
            _fail(_strings.text('Could not switch the audio output'));
          }
        case MachineSetting.refreshRate:
          final machine = ref.read(settingsViewProvider).machine;
          final rate = machine.screenRates.elementAtOrNull(position);
          if (rate == null || rate == machine.refreshRate) return;
          // Rolls back and announces a refusal itself.
          await ref
              .read(gameConfigActionsProvider)
              .setGlobalField(PerfField.refreshRate, rate);
          if (ref.mounted) {
            await ref.read(perfMenuProvider.notifier).refreshLive();
          }
      }
    } on QuickSettingsException catch (error) {
      if (ref.mounted) {
        _fail(
          _strings.labelled(
            'Could not change the setting',
            _strings.text(error.message),
          ),
        );
      }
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

  /// Adds [option] at the end of the quick menu's own list, or takes it out.
  Future<void> toggleQuickPin(EnhancementOption option) async {
    final settings = ref.read(settingsProvider);
    final pins = [...settings.quickPins];
    final added = !pins.remove(option.key);
    if (added) pins.add(option.key);
    await _save(
      settings.copyWith(quickPins: pins),
      _strings.text(
        added ? 'Added to the quick menu' : 'Removed from the quick menu',
      ),
    );
  }

  Future<void> learned(Binding learned) async {
    if (ref.read(settingsNavProvider).activity is! LearningButton) return;
    await _persistLearned(learned, clearSettingsLearning: true);
  }

  /// Persiste un nouveau bouton Guide appris depuis une autre page que Settings.
  Future<void> learnGuide(Binding learned) =>
      _persistLearned(learned, clearSettingsLearning: false);

  Future<void> _persistLearned(
    Binding learned, {
    required bool clearSettingsLearning,
  }) async {
    final settings = ref.read(settingsProvider);
    final fallback = <Binding>[];
    for (final raw in settings.fallbackBindings) {
      try {
        fallback.add(Binding.decode(raw));
      } catch (error) {
        Log.settings.warning('Skipping malformed fallback: "$raw"', error);
      }
    }
    try {
      await ref.read(configProvider.notifier).saveGuideBinding(learned);
      _input.setBindings([learned, ...fallback]);
      if (ref.mounted) {
        _toast(_strings.labelled('Guide set to', learned.describe()));
      }
    } catch (error) {
      if (ref.mounted) {
        _fail(_strings.labelled('Guide learned but could not be saved', error));
      }
    } finally {
      if (clearSettingsLearning && ref.mounted) {
        ref.read(settingsNavProvider.notifier).stopLearning();
      }
    }
  }

  /// Hides a tile from the home list. The configuration keeps the entry, so
  /// deleting its id from `hidden_entries` restores the tile.
  Future<void> removeFromList(String nodeId) async {
    final settings = ref.read(settingsProvider);
    if (settings.home.hiddenEntryIds.contains(nodeId)) return;
    await _save(
      settings.copyWith(
        home: settings.home.copyWith(
          hiddenEntryIds: {...settings.home.hiddenEntryIds, nodeId},
          // A tile that leaves the list cannot stay pinned in the favourites
          // row.
          favoriteEntries: [
            for (final id in settings.home.favoriteEntries)
              if (id != nodeId) id,
          ],
        ),
      ),
      _strings.text('Removed from the list'),
    );
  }

  /// Hides the tile [nodeId], or puts it back on the home screen.
  Future<void> toggleHidden(String nodeId) async {
    final settings = ref.read(settingsProvider);
    final hidden = settings.home.hiddenEntryIds;
    if (!hidden.contains(nodeId)) return removeFromList(nodeId);
    await _save(
      settings.copyWith(
        home: settings.home.copyWith(
          hiddenEntryIds: hidden.difference({nodeId}),
        ),
      ),
      _strings.text('Back on the home screen'),
    );
  }

  /// Pins a tile into the favourites row, or unpins it. The favourites row is
  /// built by the catalogue from `favorite_entries`; the tile itself never
  /// leaves its own section.
  Future<void> toggleFavorite(String nodeId) async {
    final settings = ref.read(settingsProvider);
    final favorites = [...settings.home.favoriteEntries];
    final added = !favorites.remove(nodeId);
    if (added) favorites.add(nodeId);
    await _save(
      settings.copyWith(
        home: settings.home.copyWith(favoriteEntries: favorites),
      ),
      _strings.text(added ? 'Added to favourites' : 'Removed from favourites'),
    );
  }

  /// Saves the value set on [row], at [position] of its editor; an unchanged
  /// value writes nothing.
  Future<void> saveEdit(RowDef row, int position) async {
    if (row.machine case final setting?) return _saveMachine(setting, position);
    final editor = row.editor;
    final settings = ref.read(settingsProvider);
    final isVirtualController = row.label == 'Virtual controller';
    final current = isVirtualController
        ? settings.copyWith(
            targetGamepad: ref.read(globalTargetGamepadProvider),
          )
        : settings;
    if (editor == null || editor.position(current) == position) return;
    final next = editor.write(current, position);
    // A new language confirms in that language.
    final strings = next.language == settings.language
        ? _strings
        : AppStrings(next.language);
    final confirmation = strings.labelled(
      row.displayLabel,
      editor.label(current, position, strings),
    );
    if (isVirtualController) {
      return _saveVirtualController(next, confirmation);
    }
    await _save(next, confirmation);
  }

  /// The controller takes the new target before the choice is kept: refused by
  /// it or by a file, both go back. Each failure has announced itself.
  Future<void> _saveVirtualController(
    Settings next,
    String confirmation,
  ) async {
    final profiles = ref.read(controllerProfilesProvider.notifier);
    final before = ref.read(controllerProfilesProvider).global.targetGamepad;
    if (!await profiles.setGlobalTarget(next.targetGamepad)) return;
    if (!ref.mounted) return;
    final editor = ref.read(controllerProfileEditorProvider);
    final applied = await editor.apply(null);
    if (!ref.mounted) return;
    if (applied && await _save(next, confirmation)) return;
    if (!ref.mounted) return;
    await profiles.setGlobalTarget(before);
    if (applied && ref.mounted) await editor.apply(null);
  }

  /// Adds a folder picked in the browser; its games appear once it is scanned.
  Future<void> addGameFolder(String folder) async {
    final settings = ref.read(settingsProvider);
    if (settings.sources.gameFolders.contains(folder)) {
      _fail(_strings.labelled('Folder already added', folder));
      return;
    }
    await _save(
      settings.copyWith(
        sources: settings.sources.copyWith(
          gameFolders: [...settings.sources.gameFolders, folder],
        ),
      ),
      _strings.labelled('Folder added', folder),
    );
  }

  /// Asks before forgetting a game folder: A on its row, or its button.
  void askRemoveGameFolder(String folder) => ref
      .read(modalProvider.notifier)
      .show(RemoveConfirmState(RemoveTarget.gameFolder, folder, name: folder));

  /// Forgets a game folder; the files themselves are left alone.
  Future<void> removeGameFolder(String folder) async {
    final settings = ref.read(settingsProvider);
    await _save(
      settings.copyWith(
        sources: settings.sources.copyWith(
          gameFolders: [
            for (final kept in settings.sources.gameFolders)
              if (kept != folder) kept,
          ],
        ),
      ),
      _strings.labelled('Folder removed', folder),
    );
  }

  /// Adds the file picked in the browser.
  Future<void> addApplication(String path) async {
    final MenuEntry entry;
    try {
      entry = await manualEntry(
        path,
        ref.read(gameLibraryPortProvider),
        icons: ref.read(iconResolverProvider),
      );
    } catch (error) {
      _fail(_strings.labelled('Could not add the application', _detail(error)));
      return;
    }
    await _addEntry(entry);
  }

  /// Adds an application picked in the list of those installed.
  Future<void> addInstalledApplication(InstalledApplication installed) async {
    final configPath = ref.read(configLoaderProvider).configPath;
    await _addEntry(
      await installedEntry(installed, configDir: p.dirname(configPath)),
    );
  }

  /// Puts [entry] at the end of the first menu section (created when the
  /// configuration has none). Its tile appears at once: the catalogue follows
  /// the configuration.
  Future<void> _addEntry(MenuEntry entry) async {
    if (ref.read(configProvider).value?.entryById(entry.id) != null) {
      _fail(_strings.labelled('Application already added', entry.title));
      return;
    }
    await _saveSections(
      (sections) => [
        if (sections.isEmpty)
          MenuSection(name: 'Apps', entries: [entry])
        else
          MenuSection(
            name: sections.first.name,
            entries: [...sections.first.entries, entry],
          ),
        ...sections.skip(1),
      ],
      _strings.labelled('Application added', entry.title),
    );
  }

  /// Settings › Applications › an application › a text row: asks for the new
  /// value with the virtual keyboard. The answer goes to the entry [id], and
  /// nowhere if it is gone meanwhile.
  Future<void> editApplicationText(String id, ApplicationRowDef row) async {
    final entry = ref.read(configProvider).value?.entryById(id);
    if (entry == null) return;
    final initial = switch (row.field) {
      ApplicationField.name => entry.title,
      ApplicationField.subtitle => entry.subtitle ?? '',
      ApplicationField.badge => entry.badge ?? '',
      ApplicationField.command => entry.exec,
      ApplicationField.arguments => joinArguments(entry.args),
      _ => null,
    };
    if (initial == null) return;
    final limit = switch (row.field) {
      ApplicationField.name => 48,
      ApplicationField.subtitle => 80,
      ApplicationField.badge => 6,
      _ => null,
    };
    final answer = await ref
        .read(textEntryProvider.notifier)
        .open(
          TextEntryRequest(
            title: _strings.text(row.label),
            initialText: initial,
            // A longer value written by hand stays editable.
            maxLength: limit == null
                ? null
                : math.max(limit, initial.characters.length),
            allowEmpty:
                row.field == ApplicationField.subtitle ||
                row.field == ApplicationField.badge ||
                row.field == ApplicationField.arguments,
          ),
        );
    if (answer == null || answer == initial) return;
    final text = row.field == ApplicationField.arguments
        ? answer
        : answer.trim();
    final List<String> arguments;
    try {
      arguments = row.field == ApplicationField.arguments
          ? parseArguments(text)
          : const [];
    } on FormatException {
      _fail(_strings.text('Unclosed quote: nothing was saved'));
      return;
    }
    await changeApplication(
      id,
      (old) => switch (row.field) {
        ApplicationField.name => old.copyWith(title: text),
        ApplicationField.subtitle => old.copyWith(
          subtitle: text,
          clearSubtitle: text.isEmpty,
        ),
        ApplicationField.badge => old.copyWith(
          badge: text,
          clearBadge: text.isEmpty,
        ),
        ApplicationField.command => old.copyWith(exec: text),
        ApplicationField.arguments => old.copyWith(args: arguments),
        _ => old,
      },
    );
  }

  /// Flips the switch [field] of the application [id].
  Future<void> toggleApplication(String id, ApplicationField field) =>
      switch (field) {
        ApplicationField.favorite => toggleFavorite(manualCatalogId(id)),
        ApplicationField.hidden => toggleHidden(manualCatalogId(id)),
        ApplicationField.fullscreen => changeApplication(
          id,
          (e) => e.copyWith(fullscreen: !e.fullscreen),
        ),
        _ => Future.value(),
      };

  /// Saves the value set on [row] of the application [id]; an unchanged value
  /// writes nothing.
  Future<void> saveApplicationEdit(
    String id,
    ApplicationRowDef row,
    int position,
  ) async {
    final editor = row.editor;
    final entry = ref.read(configProvider).value?.entryById(id);
    if (editor == null || entry == null) return;
    if (editor.position(entry) == position) return;
    await changeApplication(id, (e) => editor.write(e, position));
  }

  /// Y on a row: drops the image or the working folder.
  Future<void> clearApplicationValue(String id, ApplicationField field) =>
      changeApplication(
        id,
        (e) => switch (field) {
          ApplicationField.image => e.copyWith(clearIcon: true),
          ApplicationField.workingFolder => e.copyWith(clearCwd: true),
          _ => e,
        },
      );

  /// [updateApplication] with the usual confirmation; nothing when the entry
  /// is gone.
  Future<void> changeApplication(
    String id,
    MenuEntry Function(MenuEntry entry) change,
  ) async {
    final entry = ref.read(configProvider).value?.entryById(id);
    if (entry == null) return;
    await updateApplication(
      id,
      change,
      _strings.labelled('Application updated', change(entry).title),
    );
  }

  Future<void> _editUserName() async {
    final name = ref.read(settingsProvider).user.name;
    final answer = await ref
        .read(textEntryProvider.notifier)
        .open(
          TextEntryRequest(
            title: _strings.text('Name'),
            initialText: name,
            maxLength: math.max(24, name.characters.length),
          ),
        );
    final next = answer?.trim();
    if (next == null || next == name) return;
    final settings = ref.read(settingsProvider);
    await _save(
      settings.copyWith(user: settings.user.copyWith(name: next)),
      _strings.labelled('Name', next),
    );
  }

  /// Settings › Applications › an application › *File*: starts [path]
  /// instead. Id, image and options are kept; title, command and working
  /// folder follow the new file.
  Future<void> replaceApplicationFile(String id, String path) async {
    final MenuEntry fresh;
    try {
      fresh = await manualEntry(
        path,
        ref.read(gameLibraryPortProvider),
        icons: ref.read(iconResolverProvider),
        id: id,
      );
    } catch (error) {
      _fail(_strings.labelled('Could not add the application', _detail(error)));
      return;
    }
    await updateApplication(
      id,
      (old) => MenuEntry(
        id: id,
        title: fresh.title,
        exec: fresh.exec,
        args: fresh.args,
        cwd: fresh.cwd,
        icon: old.icon ?? fresh.icon,
        fullscreen: old.fullscreen,
        profile: old.profile,
        guideAction: old.guideAction,
        badge: old.badge,
        subtitle: old.subtitle,
      ),
      _strings.labelled('Application', fresh.title),
    );
  }

  /// Rewrites the application [id] with [change]; [confirmation] is toasted.
  Future<void> updateApplication(
    String id,
    MenuEntry Function(MenuEntry entry) change,
    String confirmation,
  ) => _saveSections(
    (sections) => [
      for (final section in sections)
        MenuSection(
          name: section.name,
          entries: [
            for (final entry in section.entries)
              if (entry.id == id) change(entry) else entry,
          ],
        ),
    ],
    confirmation,
  );

  /// Forgets the application [id]; the file itself is left alone.
  Future<void> removeApplication(String id) async {
    // Favourites and hidden tiles hold catalogue node ids; the raw id is what
    // older files may contain.
    final listIds = {manualCatalogId(id), id};
    final title = ref.read(configProvider).value?.entryById(id)?.title ?? id;
    try {
      await ref
          .read(configProvider.notifier)
          .saveSections(
            (sections) => [
              for (final section in sections)
                MenuSection(
                  name: section.name,
                  entries: [
                    for (final entry in section.entries)
                      if (entry.id != id) entry,
                  ],
                ),
            ],
            changeSettings: (settings) => settings.copyWith(
              home: settings.home.copyWith(
                favoriteEntries: [
                  for (final favorite in settings.home.favoriteEntries)
                    if (!listIds.contains(favorite)) favorite,
                ],
                hiddenEntryIds: settings.home.hiddenEntryIds.difference(
                  listIds,
                ),
              ),
            ),
          );
      _toast(_strings.labelled('Application removed', title));
    } catch (error) {
      _fail(_strings.labelled('Could not save setting', error));
    }
  }

  /// Stores [picture] as the profile picture, picked in the browser of
  /// Settings › Profile. The path is kept as picked, so a picture under the
  /// config folder stays readable in `config.toml`.
  Future<void> setAvatarPicture(String picture) async {
    final settings = ref.read(settingsProvider);
    await _save(
      settings.copyWith(user: settings.user.copyWith(avatar: picture)),
      _strings.labelled('Picture', p.basename(picture)),
    );
  }

  /// Steam, Flatpak, `.desktop`, emulation and the game folders, at once.
  Future<void> _rescanLibrary() async {
    try {
      final found = await ref.read(libraryScanProvider.notifier).run();
      if (found == null || !ref.mounted) return;
      _toast(_strings.catalogueRefreshed(found));
    } catch (error) {
      if (ref.mounted) {
        _fail(
          _strings.labelled('Could not scan the game folders', _detail(error)),
        );
      }
    }
  }

  /// False when it could not be written, which has been said.
  Future<bool> _save(Settings settings, String confirmation) async {
    try {
      await ref.read(configProvider.notifier).saveSettings(settings);
      _toast(confirmation);
      return true;
    } catch (error) {
      _fail(_strings.labelled('Could not save setting', error));
      return false;
    }
  }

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
