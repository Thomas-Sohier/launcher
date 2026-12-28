part of 'settings_schema.dart';

final List<CatDef> _hardwareCategories = [
  // --- Zone: Hardware & power ------------------------------------------------
  CatDef(
    SettingsCategoryId.controllers,
    'Controllers',
    LucideIcons.layoutGrid,
    subtitle:
        'TrueStrike controllers, InputPlumber, Guide button, vibration and joystick LED rings',
    zone: 'Hardware & power',
    [
      const RowDef(
        'Devices',
        title: 'Detected devices',
        value: _controllerCount,
        isSectionHeading: true,
        divided: false,
      ),
      const RowDef(
        'Connected controllers',
        id: SettingsRowId.connectedControllers,
        title: 'Open the controller manager',
        description: 'Connected controllers, Bluetooth pairing and batteries',
        action: SettingsRowAction.openControllers,
        navigates: true,
      ),
      const RowDef('Virtual profile and input', isSectionHeading: true),
      RowDef(
        'Virtual controller',
        id: SettingsRowId.virtualController,
        title: 'Default virtual controller (InputPlumber)',
        look: RowLook.segments,
        machine: MachineSetting.virtualController,
        machineEditor: _virtualControllerEditor,
        needs: _controllerProfile,
        description:
            'DualSense mode exposes the native gyroscope and right touchpad to supported games.',
      ),
      RowDef(
        'Guide button',
        title: 'Launcher Guide button',
        icon: LucideIcons.gamepad2,
        value: (v, s, strings) => v.guideBinding.describe(),
        action: SettingsRowAction.reassignGuide,
        needs: _guideLearning,
        description: 'Short press to open the in-game overlay',
      ),
      RowDef(
        'Touchpad',
        title: 'Right touchpad active in launcher',
        action: SettingsRowAction.toggleTouchpad,
        unavailable: (v) => _sensorReason(v, PadSensor.touchpad),
        description: 'Moves the cursor in menus and desktop windows',
      ),
      RowDef(
        'Gyroscope',
        title: 'Gyroscope enabled by default',
        action: SettingsRowAction.toggleGyroscope,
        unavailable: (v) => _sensorReason(v, PadSensor.gyroscope),
        description: 'Synced with the quick menu',
      ),
      const RowDef(
        'Feedback & lighting',
        icon: LucideIcons.sparkles,
        value: _ledSummary,
        isSectionHeading: true,
      ),
      RowDef(
        'Vibration',
        title: 'Vibration intensity',
        look: RowLook.segments,
        editor: _rumbleIntensityEditor,
        needs: _rumble,
      ),
      RowDef(
        'Joystick LEDs',
        title: 'Joystick LEDs (RGB rings)',
        look: RowLook.segments,
        editor: _ledModeEditor,
        needs: _leds,
        help: joystickLedsHelp,
      ),
    ],
  ),
  CatDef(
    SettingsCategoryId.power,
    'Power & display',
    LucideIcons.zap,
    subtitle:
        '8.8″ 60/144 Hz panel, smart dock, 80 % limit, AC/Battery profile and Auto Eco mode',
    zone: 'Hardware & power',
    [
      const RowDef('Battery life', isSectionHeading: true, divided: false),
      RowDef(
        'Energy preset',
        title: 'What matters most',
        look: RowLook.segments,
        editor: _energyPresetEditor,
        needs: _battery,
        help: batteryLifeHelp,
      ),
      // Screen, dock and sleep belong to the console session: elsewhere another
      // session drives the display.
      const RowDef('Built-in display and dock', isSectionHeading: true),
      RowDef(
        'Native refresh rate',
        look: RowLook.segments,
        machine: MachineSetting.refreshRate,
        machineEditor: RefreshRateEditor((v) => v.machine),
        unavailable: _refreshRateReason,
        needs: _blanking,
        help: refreshRateHelp,
      ),
      RowDef(
        'HDR',
        action: SettingsRowAction.toggleHdr,
        unavailable: (v) => _toggleReason(v.machine.toggles.hdr),
        needs: _blanking,
        description: 'Synced with the quick menu',
      ),
      RowDef(
        'Smart dock mode',
        toggle: RowToggle(
          read: (s) => s.energy.smartDock,
          apply: (s, {required on}) =>
              s.copyWith(energy: s.energy.copyWith(smartDock: on)),
        ),
        needs: _blanking,
        help: smartDockHelp,
        description:
            'Turns off the internal display and routes audio to HDMI when an external display is detected',
      ),
      RowDef(
        'Screen off',
        editor: _screenOffEditor,
        needs: _blanking,
        help: screenOffHelp,
        description: 'Idle on the home screen · the console stays awake',
      ),
      RowDef(
        'Auto sleep',
        title: 'Automatic sleep',
        editor: _autoSleepEditor,
        needs: _blankingOnBattery,
        help: autoSleepHelp,
        description: 'On battery after the screen turns off',
      ),
      RowDef(
        'Panel backlight saving',
        editor: _panelSavingEditor,
        needs: _panelSaving,
        help: panelSavingHelp,
        description:
            'On battery · lowers the backlight, colours shift a little',
      ),
      const RowDef('Battery', isSectionHeading: true),
      const RowDef(
        'Charge limit',
        title: 'Limit charge to 80 %',
        action: SettingsRowAction.toggleChargeLimit,
        needs: _chargeLimit,
        help: chargeLimitHelp,
        description:
            'Preserves battery health while the console stays plugged in or docked',
      ),
      RowDef(
        'Low battery warning',
        title: 'Low battery warning (console)',
        editor: _lowBatteryWarningEditor,
        needs: _battery,
      ),
      RowDef(
        'Controller low battery warning',
        title: 'Low battery warning (TrueStrike controllers)',
        editor: _lowControllerBatteryWarningEditor,
        description: 'Monitors the left and right controllers separately',
      ),
      const RowDef(
        'AC / Battery',
        title: 'AC / Battery profile',
        value: acBatterySummary,
        isSectionHeading: true,
      ),
      RowDef(
        'AC / Battery profile',
        title: 'Automatic AC / Battery switching',
        toggle: RowToggle(
          read: (s) => s.powerProfile.enabled,
          apply: (s, {required on}) =>
              s.copyWith(powerProfile: s.powerProfile.copyWith(enabled: on)),
        ),
        needs: _battery,
        help: powerSourceHelp,
        description:
            'Adjusts TDP and refresh rate to the power source; on battery, the lower of this and the game profile applies',
      ),
      RowDef(
        'AC TDP',
        title: 'TDP on AC',
        look: RowLook.slider,
        needs: _battery,
        underSwitch: _powerProfileOn,
        help: mainsTdpHelp,
        editor: NumberEditor<Settings>(
          minimum: PowerProfileSettings.minTdpWatts,
          maximum: PowerProfileSettings.maxTdpWatts,
          format: ecoTdpLabel,
          read: (s) => s.powerProfile.acTdpWatts,
          apply: (s, watts) => s.copyWith(
            powerProfile: s.powerProfile.copyWith(acTdpWatts: watts),
          ),
        ),
      ),
      RowDef(
        'AC refresh rate',
        title: 'Refresh rate on AC',
        look: RowLook.segments,
        needs: _battery,
        underSwitch: _powerProfileOn,
        editor: _acRefreshEditor,
        help: refreshRateHelp,
      ),
      RowDef(
        'Battery TDP',
        title: 'TDP on battery',
        look: RowLook.slider,
        needs: _battery,
        underSwitch: _powerProfileOn,
        help: batteryTdpHelp,
        forecast: (view, settings, watts, strings) =>
            _batteryForecast(view, strings, watts),
        editor: NumberEditor<Settings>(
          minimum: PowerProfileSettings.minTdpWatts,
          maximum: PowerProfileSettings.maxTdpWatts,
          format: ecoTdpLabel,
          read: (s) => s.powerProfile.batteryTdpWatts,
          apply: (s, watts) => s.copyWith(
            powerProfile: s.powerProfile.copyWith(batteryTdpWatts: watts),
          ),
        ),
      ),
      RowDef(
        'Battery refresh rate',
        title: 'Refresh rate on battery',
        look: RowLook.segments,
        needs: _battery,
        underSwitch: _powerProfileOn,
        editor: _batteryRefreshEditor,
        help: batteryRefreshHelp,
      ),
      const RowDef(
        'Eco',
        title: 'Automatic Eco mode',
        value: autoEcoSummary,
        isSectionHeading: true,
      ),
      RowDef(
        'Auto eco mode',
        title: 'Enable Eco mode below a battery threshold',
        toggle: RowToggle(
          read: (s) => s.eco.enabled,
          apply: (s, {required on}) =>
              s.copyWith(eco: s.eco.copyWith(enabled: on)),
        ),
        needs: _battery,
        help: ecoModeHelp,
        description:
            'Automatically caps power and frame rate to finish your session',
      ),
      RowDef(
        'Eco threshold',
        title: 'Trigger threshold',
        look: RowLook.slider,
        needs: _battery,
        underSwitch: _ecoOn,
        help: ecoThresholdHelp,
        editor: NumberEditor<Settings>(
          minimum: BatteryEcoSettings.minThresholdPercent,
          maximum: BatteryEcoSettings.maxThresholdPercent,
          step: 5,
          format: _ecoThresholdLabel,
          read: (s) => s.eco.thresholdPercent,
          apply: (s, percent) =>
              s.copyWith(eco: s.eco.copyWith(thresholdPercent: percent)),
        ),
      ),
      RowDef(
        'Eco TDP',
        title: 'TDP cap in Eco mode',
        look: RowLook.slider,
        needs: _battery,
        underSwitch: _ecoOn,
        help: ecoTdpHelp,
        forecast: (view, settings, watts, strings) => _batteryForecast(
          view,
          strings,
          watts,
          percent: settings.eco.thresholdPercent,
        ),
        editor: NumberEditor<Settings>(
          minimum: BatteryEcoSettings.minTdpWatts,
          maximum: BatteryEcoSettings.maxTdpWatts,
          format: ecoTdpLabel,
          read: (s) => s.eco.tdpWatts,
          apply: (s, watts) => s.copyWith(eco: s.eco.copyWith(tdpWatts: watts)),
        ),
      ),
      RowDef(
        'Eco FPS limit',
        title: 'Frame rate limit in Eco mode',
        needs: _battery,
        underSwitch: _ecoOn,
        editor: _ecoFpsEditor,
        help: ecoFpsHelp,
      ),
      RowDef(
        'Eco brightness',
        title: 'Brightness in Eco mode',
        look: RowLook.slider,
        needs: _battery,
        underSwitch: _ecoOn,
        help: ecoBrightnessHelp,
        editor: NumberEditor<Settings>(
          minimum: BatteryEcoSettings.minBrightnessPercent,
          maximum: BatteryEcoSettings.maxBrightnessPercent,
          step: 5,
          largeStep: 20,
          format: _ecoBrightnessLabel,
          read: (s) => s.eco.brightnessPercent,
          apply: (s, percent) =>
              s.copyWith(eco: s.eco.copyWith(brightnessPercent: percent)),
        ),
      ),
      const RowDef('Performance', title: '', isSectionHeading: true),
      const RowDef(
        'Performance profiles',
        title: 'Open performance & game profiles',
        icon: LucideIcons.gauge,
        action: SettingsRowAction.openGameConfig,
        navigates: true,
        description:
            'Manual TDP settings, GPU clock, OptiScaler, MAKO and per-game profiles',
      ),
    ],
  ),
];
