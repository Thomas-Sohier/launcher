part of 'settings_schema.dart';

final List<CatDef> _interfaceCategories = [
  // --- Zone: Interface -------------------------------------------------------
  CatDef(
    SettingsCategoryId.profile,
    'Profile',
    LucideIcons.user,
    zone: 'Interface',
    [
      const RowDef('Play statistics', isSectionHeading: true, divided: false),
      const RowDef(
        'Activity statistics',
        id: SettingsRowId.activityStatistics,
        value: activityStatsSummary,
        action: SettingsRowAction.openActivityStats,
        navigates: true,
      ),
      const RowDef('User session', isSectionHeading: true),
      RowDef(
        'Local playtime tracking',
        description: 'Records session duration for each application',
        toggle: RowToggle(
          read: (s) => s.trackPlayTime,
          apply: (s, {required on}) => s.copyWith(trackPlayTime: on),
        ),
      ),
      const RowDef('Identity', isSectionHeading: true),
      RowDef(
        'Name',
        value: (v, s, strings) =>
            s.user.name.trim().isEmpty ? strings.text('Not set') : s.user.name,
        action: SettingsRowAction.editUserName,
        opensKeyboard: true,
      ),
      RowDef('Picture', editor: _avatarEditor),
      RowDef(
        'Choose a picture…',
        value: (v, s, strings) => strings.text('Browse'),
        action: SettingsRowAction.pickAvatarPicture,
        navigates: true,
      ),
    ],
  ),
  CatDef(
    SettingsCategoryId.appearance,
    'Appearance',
    LucideIcons.palette,
    zone: 'Interface',
    [
      const RowDef(
        'System accent colour',
        isSectionHeading: true,
        description:
            'Applies uniformly to active tiles, segments, sliders, icons and '
            'LED rings.',
      ),
      RowDef('Accent colour', editor: _accentEditor, look: RowLook.swatches),
      const RowDef('Readability and behaviour', isSectionHeading: true),
      RowDef(
        'Interface size',
        look: RowLook.slider,
        editor: NumberEditor<Settings>(
          minimum: (Settings.minUiScale * 100).round(),
          maximum: (Settings.maxUiScale * 100).round(),
          step: 5,
          largeStep: 25,
          format: percentLabel,
          read: (s) => (s.uiScale * 100).round(),
          apply: (s, percent) => s.copyWith(uiScale: percent / 100),
        ),
      ),
      RowDef(
        'Interface animations',
        description:
            'Smooth transitions of the drawers and the controller focus',
        toggle: RowToggle(
          read: (s) => s.animations,
          apply: (s, {required on}) => s.copyWith(animations: on),
        ),
      ),
      RowDef(
        'Complete quick menu by default',
        description:
            'Shows every expert setting (GPU, CPU, SMT) as soon as it opens',
        toggle: RowToggle(
          read: (s) => s.quickMenuComplete,
          apply: (s, {required on}) => s.copyWith(quickMenuComplete: on),
        ),
      ),
      const RowDef('Screen', isSectionHeading: true),
      RowDef(
        'Brightness',
        look: RowLook.slider,
        machine: MachineSetting.brightness,
        machineEditor: _levelEditor((m) => m.brightness),
        unavailable: (v) => v.machine.externalScreen
            ? 'Not available on this screen'
            : _machineReason(v, ready: v.machine.brightness != null),
      ),
      RowDef(
        'Night light',
        description: 'Reduces blue light in the evening',
        action: SettingsRowAction.toggleNightMode,
        unavailable: (v) => _toggleReason(v.machine.toggles.nightMode),
      ),
    ],
  ),
  CatDef(
    SettingsCategoryId.home,
    'Home',
    LucideIcons.house,
    zone: 'Interface',
    [
      const RowDef('Layout', isSectionHeading: true),
      RowDef('Folder organisation', editor: _folderSourcesEditor),
      RowDef(
        'Tile order',
        editor: _homeOrderEditor,
        description: 'Last launched first, or the order of the configuration',
      ),
      RowDef('Tile shape', editor: _tileRatioEditor, look: RowLook.segments),
      RowDef(
        'Home filters',
        description: 'Shows the bar of the sources, changed with L and R',
        toggle: RowToggle(
          read: (s) => s.home.filters,
          apply: (s, {required on}) =>
              s.copyWith(home: s.home.copyWith(filters: on)),
        ),
      ),
      const RowDef('Grid density', isSectionHeading: true),
      RowDef(
        'Home row limit',
        description: 'Maximum games on the home row before "All software"',
        editor: NumberEditor<Settings>(
          minimum: HomeSettings.minRowLimit,
          maximum: HomeSettings.maxRowLimit,
          read: (s) => s.home.rowLimit,
          apply: (s, limit) =>
              s.copyWith(home: s.home.copyWith(rowLimit: limit)),
        ),
      ),
      RowDef(
        'Grid columns',
        description: 'Tiles across the home screen and the folder grids',
        editor: NumberEditor<Settings>(
          minimum: HomeSettings.minGridColumns,
          maximum: HomeSettings.maxGridColumns,
          read: (s) => s.home.gridColumns,
          apply: (s, columns) =>
              s.copyWith(home: s.home.copyWith(gridColumns: columns)),
        ),
      ),
      const RowDef('Status bar and shortcuts', isSectionHeading: true),
      RowDef(
        'Clock in the status bar',
        editor: _clockEditor,
        look: RowLook.segments,
      ),
      RowDef(
        'Show date',
        toggle: RowToggle(
          read: (s) => s.statusBar.showDate,
          apply: (s, {required on}) =>
              s.copyWith(statusBar: s.statusBar.copyWith(showDate: on)),
        ),
      ),
      RowDef(
        'Show console battery',
        toggle: RowToggle(
          read: (s) => s.statusBar.showBattery,
          apply: (s, {required on}) =>
              s.copyWith(statusBar: s.statusBar.copyWith(showBattery: on)),
        ),
      ),
      RowDef(
        'Show controller battery',
        description: 'Shows the left / right level in the top bar',
        toggle: RowToggle(
          read: (s) => s.statusBar.showControllerBattery,
          apply: (s, {required on}) => s.copyWith(
            statusBar: s.statusBar.copyWith(showControllerBattery: on),
          ),
        ),
      ),
      RowDef(
        'Show the network',
        toggle: RowToggle(
          read: (s) => s.statusBar.showNetwork,
          apply: (s, {required on}) =>
              s.copyWith(statusBar: s.statusBar.copyWith(showNetwork: on)),
        ),
      ),
      RowDef(
        'Desktop mode button in the dock',
        description: 'Adds quick access to the desktop session',
        toggle: RowToggle(
          read: (s) => s.home.showDesktopButton,
          apply: (s, {required on}) =>
              s.copyWith(home: s.home.copyWith(showDesktopButton: on)),
        ),
        needs: _desktopMode,
      ),
    ],
  ),
  CatDef(
    SettingsCategoryId.audio,
    'Audio',
    LucideIcons.volume2,
    zone: 'Interface',
    [
      const RowDef('Output and built-in speakers', isSectionHeading: true),
      RowDef(
        'Output device',
        look: RowLook.segments,
        machine: MachineSetting.audioOutput,
        machineEditor: AudioRouteEditor((v) => v.machine.audioRoutes),
        unavailable: (v) =>
            _machineReason(v, ready: v.machine.audioRoutes.isNotEmpty),
      ),
      RowDef(
        'Master volume',
        icon: LucideIcons.volume2,
        look: RowLook.slider,
        machine: MachineSetting.volume,
        machineEditor: _levelEditor((m) => m.volume, minimum: 0),
        unavailable: (v) => _machineReason(v, ready: v.machine.volume != null),
      ),
      const RowDef('Input and interface effects', isSectionHeading: true),
      RowDef(
        'Mute microphone',
        description: 'Synced with the quick menu',
        action: SettingsRowAction.toggleMicrophoneMute,
        unavailable: (v) => _toggleReason(v.machine.toggles.microphone),
      ),
      RowDef(
        'Launcher sound effects',
        description: 'Discreet sounds when moving with the controller',
        toggle: RowToggle(
          read: (s) => s.sound.effects,
          apply: (s, {required on}) =>
              s.copyWith(sound: s.sound.copyWith(effects: on)),
        ),
      ),
      RowDef(
        'Effect volume',
        look: RowLook.slider,
        editor: NumberEditor<Settings>(
          minimum: 5,
          maximum: 100,
          step: 5,
          largeStep: 20,
          format: percentLabel,
          read: (s) => (s.sound.volume * 100).round(),
          apply: (s, percent) =>
              s.copyWith(sound: s.sound.copyWith(volume: percent / 100)),
        ),
        enabledWhen: (s) => s.sound.effects,
      ),
    ],
  ),
];
