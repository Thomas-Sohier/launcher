part of 'settings_actions.dart';

mixin _SettingsActionsSystem on _SettingsActionsBase {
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
        case MachineSetting.virtualController:
          await _saveVirtualController(position);
        case MachineSetting.sleepTimer:
          final minutes = sleepTimerMinutesChoices.elementAtOrNull(position);
          final current = switch (ref.read(sleepTimerProvider)) {
            SleepTimerOff() => 0,
            SleepTimerActive(:final total) => total.inMinutes,
          };
          if (minutes == null || minutes == current) return;
          ref.read(sleepTimerProvider.notifier).setMinutes(minutes);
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
      try {
        await ref.read(configProvider.notifier).saveGuideBinding(learned);
      } catch (error) {
        if (ref.mounted) {
          _fail(
            _strings.labelled('Guide learned but could not be saved', error),
          );
        }
        return;
      }
      if (!ref.mounted) return;
      try {
        _input.setBindings([learned, ...fallback]);
        _toast(_strings.labelled('Guide set to', learned.describe()));
      } catch (error, st) {
        Log.settings.warning(
          'Guide saved but could not update bindings',
          error,
          st,
        );
        if (ref.mounted) {
          _fail(_strings.labelled('Could not change the setting', error));
        }
      }
    } finally {
      if (clearSettingsLearning && ref.mounted) {
        ref.read(settingsNavProvider.notifier).stopLearning();
      }
    }
  }

  /// Saves the value set on [row], at [position] of its editor; an unchanged
  /// value writes nothing.
  Future<void> saveEdit(RowDef row, int position) async {
    if (row.machine case final setting?) {
      var clamped = position;
      if (row.machineEditor case final editor?) {
        final view = ref.read(settingsViewProvider);
        clamped = position.clamp(editor.min(view), editor.max(view));
      }
      return _saveMachine(setting, clamped);
    }
    final editor = row.editor;
    final settings = ref.read(settingsProvider);
    if (editor == null) return;
    final clamped = position.clamp(editor.min(settings), editor.max(settings));
    if (editor.position(settings) == clamped) return;
    final next = editor.write(settings, clamped);
    // A new language confirms in that language.
    final strings = next.language == settings.language
        ? _strings
        : AppStrings(next.language);
    final confirmation = strings.labelled(
      row.displayLabel,
      editor.label(settings, clamped, strings),
    );
    await _save(next, confirmation);
  }

  /// Kept by the controller profiles, never by `config.toml`, through the
  /// editor the game configuration uses. A refusal has announced itself.
  Future<void> _saveVirtualController(int position) async {
    final target = GamepadTarget.values.elementAtOrNull(position);
    if (target == null || target == ref.read(globalTargetGamepadProvider)) {
      return;
    }
    final view = ref.read(settingsViewProvider);
    final row = kSettingsSchema
        .expand((category) => category.rows)
        .firstWhere((row) => row.id == SettingsRowId.virtualController);
    final confirmation = _strings.labelled(
      row.displayLabel,
      row.machineEditor!.label(view, position, _strings),
    );
    final kept = await ref
        .read(controllerProfileEditorProvider)
        .setTarget(null, target);
    if (!ref.mounted || !kept) return;
    // A file that refused it has put the former target back.
    if (ref.read(globalTargetGamepadProvider) == target) _toast(confirmation);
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
    if (!ref.mounted) return;
    final next = answer?.trim();
    if (next == null || next == name) return;
    final settings = ref.read(settingsProvider);
    await _save(
      settings.copyWith(user: settings.user.copyWith(name: next)),
      _strings.labelled('Name', next),
    );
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
}
