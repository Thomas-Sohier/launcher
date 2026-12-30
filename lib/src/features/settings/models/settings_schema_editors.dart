part of 'settings_schema.dart';

String _tileRatioLabel(double ratio) {
  for (final (width, height) in const [(4, 3), (3, 2), (2, 3), (21, 9)]) {
    if ((ratio - width / height).abs() < .01) return '$width:$height';
  }
  return ratio.toStringAsFixed(2);
}

String percentLabel(int percent, AppStrings strings) => '$percent %';

String screenOffLabel(int minutes, AppStrings strings) =>
    minutes == 0 ? strings.text('Never') : '$minutes min';

String lowBatteryWarningLabel(int percent, AppStrings strings) =>
    percent == 0 ? strings.text('Warning off') : '$percent %';

String ecoFpsLabel(int fps, AppStrings strings) => strings.framesPerSecond(fps);

String _ecoThresholdLabel(int percent, AppStrings strings) => '≤ $percent %';

String ecoTdpLabel(int watts, AppStrings strings) => '$watts W';

String folderSourcesLabel(Set<String> sources, AppStrings strings) {
  final grouped = CatalogOrganizer.grouped(sources);
  if (grouped.isEmpty) return strings.text('None');
  if (grouped.length == LibraryFilter.folders.length) {
    return strings.text('All sources');
  }
  return grouped.map((category) => strings.text(category.label)).join(', ');
}

String homeOrderLabel(HomeOrder order, AppStrings strings) =>
    strings.text(switch (order) {
      HomeOrder.recent => 'Last launched',
      HomeOrder.config => 'Configuration',
    });

/// Clock row choices; null hides the clock.
const _clockChoices = <ClockFormat?>[ClockFormat.h24, ClockFormat.h12, null];

String _clockChoiceLabel(ClockFormat? format, AppStrings strings) =>
    strings.text(switch (format) {
      null => 'Hidden',
      ClockFormat.h24 => '24 h',
      ClockFormat.h12 => '12 h',
    });

/// Each language under its own name, whichever is in use.
const _languageNames = {'fr': 'Français', 'en': 'English'};

/// The avatars the Picture row offers; a picture or another colour is custom.
final _avatarChoices = <ProfileAvatar>[
  const AutomaticAvatar(),
  for (final preset in profileAvatarPresets) ColourAvatar(preset.color),
];

final _avatarEditor = ChoiceEditor<Settings, ProfileAvatar>(
  options: _avatarChoices,
  isCurrent: (s, avatar) => parseProfileAvatar(s.user.avatar) == avatar,
  apply: (s, avatar) => s.copyWith(
    user: s.user.copyWith(
      avatar: encodeProfileAvatar(avatar),
      clearAvatar: avatar is AutomaticAvatar,
    ),
  ),
  optionLabel: profileAvatarLabel,
  customLabel: (s, strings) =>
      profileAvatarLabel(parseProfileAvatar(s.user.avatar), strings),
);

final _languageEditor = ChoiceEditor<Settings, String>(
  options: ['auto', ..._languageNames.keys],
  isCurrent: (s, language) => s.language == language,
  apply: (s, language) => s.copyWith(language: language),
  optionLabel: (language, strings) =>
      _languageNames[language] ?? strings.text('Automatic'),
);

final _updateChannelEditor = ChoiceEditor<Settings, UpdateChannel>(
  options: UpdateChannel.values,
  isCurrent: (s, channel) => s.updateChannel == channel,
  apply: (s, channel) => s.copyWith(updateChannel: channel),
  optionLabel: (channel, strings) => strings.text(switch (channel) {
    UpdateChannel.stable => 'Stable',
    UpdateChannel.beta => 'Beta',
  }),
);

final _accentEditor = ChoiceEditor<Settings, ({String label, Color color})>(
  options: settingsAccentChoices,
  isCurrent: (s, choice) => s.accent == choice.color,
  apply: (s, choice) => s.copyWith(accent: choice.color),
  optionLabel: (choice, strings) => strings.text(choice.label),
);

final _tileRatioEditor = ChoiceEditor<Settings, ({String label, double ratio})>(
  options: settingsTileRatioChoices,
  isCurrent: (s, choice) => (choice.ratio - s.home.tileAspectRatio).abs() < .01,
  apply: (s, choice) =>
      s.copyWith(home: s.home.copyWith(tileAspectRatio: choice.ratio)),
  optionLabel: (choice, strings) => strings.text(choice.label),
  customLabel: (s, strings) => _tileRatioLabel(s.home.tileAspectRatio),
);

final _screenOffEditor = ChoiceEditor<Settings, int>(
  options: EnergySettings.screenOffChoices,
  isCurrent: (s, minutes) => s.energy.screenOffMinutes == minutes,
  apply: (s, minutes) =>
      s.copyWith(energy: s.energy.copyWith(screenOffMinutes: minutes)),
  optionLabel: screenOffLabel,
  customLabel: (s, strings) =>
      screenOffLabel(s.energy.screenOffMinutes, strings),
);

final _autoSleepEditor = ChoiceEditor<Settings, int>(
  options: EnergySettings.autoSleepChoices,
  isCurrent: (s, minutes) => s.energy.autoSleepMinutes == minutes,
  apply: (s, minutes) =>
      s.copyWith(energy: s.energy.copyWith(autoSleepMinutes: minutes)),
  optionLabel: screenOffLabel,
  customLabel: (s, strings) =>
      screenOffLabel(s.energy.autoSleepMinutes, strings),
);

final _energyPresetEditor = ChoiceEditor<Settings, EnergyPreset>(
  options: EnergyPreset.values,
  isCurrent: (s, preset) => preset.matches(s),
  apply: (s, preset) => preset.apply(s),
  optionLabel: (preset, strings) => strings.text(switch (preset) {
    EnergyPreset.longest => 'Longest battery life',
    EnergyPreset.balanced => 'Balanced',
    EnergyPreset.performance => 'Performance',
  }),
);

const _panelSavingLabels = ['Off', 'Light', 'Moderate', 'Strong', 'Maximum'];

String _ecoBrightnessLabel(int percent, AppStrings strings) =>
    percent >= BatteryEcoSettings.maxBrightnessPercent
    ? strings.text('Unchanged')
    : percentLabel(percent, strings);

/// What the battery lasts at [tdpWatts], or what [percent] of it does.
String _batteryForecast(
  SettingsView view,
  AppStrings strings,
  int tdpWatts, {
  int? percent,
}) {
  final forecast = view.energyForecast;
  final watts = forecast.wattsAt(tdpWatts);
  if (watts == null) return '';
  return strings.batteryForecast(
    watts,
    left: percent == null ? null : forecast.lifeAt(tdpWatts, percent: percent),
    fullCharge: forecast.lifeAt(tdpWatts),
  );
}

final _ledModeEditor = ChoiceEditor<Settings, LedMode>(
  options: LedMode.values,
  isCurrent: (s, mode) => s.ledMode == mode,
  apply: (s, mode) => s.copyWith(ledMode: mode),
  optionLabel: (mode, strings) => switch (mode) {
    LedMode.off => strings.text('Rings unlit'),
    LedMode.accent => strings.text('Accent color'),
    LedMode.white => strings.text('White'),
  },
);

final _rumbleIntensityEditor = ChoiceEditor<Settings, RumbleIntensity>(
  options: RumbleIntensity.values,
  isCurrent: (s, intensity) => s.rumbleIntensity == intensity,
  apply: (s, intensity) => s.copyWith(rumbleIntensity: intensity),
  optionLabel: (intensity, strings) => switch (intensity) {
    RumbleIntensity.off => strings.text('No vibration'),
    RumbleIntensity.low => strings.text('Low'),
    RumbleIntensity.medium => strings.text('Moderate'),
    RumbleIntensity.high => strings.text('Strong'),
  },
);

final _lowBatteryWarningEditor = ChoiceEditor<Settings, int>(
  options: EnergySettings.lowBatteryWarningChoices,
  isCurrent: (s, percent) => s.energy.lowBatteryWarningPercent == percent,
  apply: (s, percent) =>
      s.copyWith(energy: s.energy.copyWith(lowBatteryWarningPercent: percent)),
  optionLabel: lowBatteryWarningLabel,
  customLabel: (s, strings) =>
      lowBatteryWarningLabel(s.energy.lowBatteryWarningPercent, strings),
);

final _lowControllerBatteryWarningEditor = ChoiceEditor<Settings, int>(
  options: EnergySettings.lowBatteryWarningChoices,
  isCurrent: (s, percent) =>
      s.energy.lowControllerBatteryWarningPercent == percent,
  apply: (s, percent) => s.copyWith(
    energy: s.energy.copyWith(lowControllerBatteryWarningPercent: percent),
  ),
  optionLabel: lowBatteryWarningLabel,
  customLabel: (s, strings) => lowBatteryWarningLabel(
    s.energy.lowControllerBatteryWarningPercent,
    strings,
  ),
);

final _ecoFpsEditor = ChoiceEditor<Settings, int>(
  options: BatteryEcoSettings.fpsChoices,
  isCurrent: (s, fps) => s.eco.fpsLimit == fps,
  apply: (s, fps) => s.copyWith(eco: s.eco.copyWith(fpsLimit: fps)),
  optionLabel: ecoFpsLabel,
  customLabel: (s, strings) => ecoFpsLabel(s.eco.fpsLimit, strings),
);

final _panelSavingEditor = NumberEditor<Settings>(
  minimum: 0,
  maximum: EnergySettings.maxPanelSavingLevel,
  largeStep: 0,
  format: (level, strings) => strings.text(
    _panelSavingLabels[level.clamp(0, _panelSavingLabels.length - 1)],
  ),
  read: (s) => s.energy.panelSavingLevel,
  apply: (s, level) =>
      s.copyWith(energy: s.energy.copyWith(panelSavingLevel: level)),
);

String _refreshLabel(int hz, AppStrings strings) => '$hz Hz';

final _acRefreshEditor = ChoiceEditor<Settings, int>(
  options: PowerProfileSettings.refreshChoices,
  isCurrent: (s, hz) => s.powerProfile.acRefreshRate == hz,
  apply: (s, hz) =>
      s.copyWith(powerProfile: s.powerProfile.copyWith(acRefreshRate: hz)),
  optionLabel: _refreshLabel,
  customLabel: (s, strings) =>
      _refreshLabel(s.powerProfile.acRefreshRate, strings),
);

final _batteryRefreshEditor = ChoiceEditor<Settings, int>(
  options: PowerProfileSettings.refreshChoices,
  isCurrent: (s, hz) => s.powerProfile.batteryRefreshRate == hz,
  apply: (s, hz) =>
      s.copyWith(powerProfile: s.powerProfile.copyWith(batteryRefreshRate: hz)),
  optionLabel: _refreshLabel,
  customLabel: (s, strings) =>
      _refreshLabel(s.powerProfile.batteryRefreshRate, strings),
);

/// Read only, as the other values of the machine: `SettingsActions` writes it.
final _virtualControllerEditor = ChoiceEditor<SettingsView, GamepadTarget>(
  options: GamepadTarget.values,
  isCurrent: (v, target) => v.machine.targetGamepad == target,
  apply: (v, target) => v,
  optionLabel: (target, strings) => switch (target) {
    GamepadTarget.xb360 => 'Xbox 360',
    GamepadTarget.ds5 => strings.text('DualSense (Gyro + touchpad)'),
  },
);

/// None, or every source; any other mix is custom. Folder names this version
/// does not know are kept by both.
final _folderSourcesEditor = ChoiceEditor<Settings, bool>(
  options: const [false, true],
  isCurrent: (s, all) =>
      CatalogOrganizer.grouped(s.home.folderSources).length ==
      (all ? LibraryFilter.folders.length : 0),
  apply: (s, all) => s.copyWith(
    home: s.home.copyWith(
      folderSources: {
        ...s.home.folderSources.where(
          (name) => !CatalogOrganizer.isKnown(name),
        ),
        if (all) ...LibraryFilter.folders.map((category) => category.name),
      },
    ),
  ),
  optionLabel: (all, strings) => strings.text(all ? 'All sources' : 'None'),
  customLabel: (s, strings) =>
      folderSourcesLabel(s.home.folderSources, strings),
);

final _homeOrderEditor = ChoiceEditor<Settings, HomeOrder>(
  options: HomeOrder.values,
  isCurrent: (s, order) => s.home.order == order,
  apply: (s, order) => s.copyWith(home: s.home.copyWith(order: order)),
  optionLabel: homeOrderLabel,
);

final _clockEditor = ChoiceEditor<Settings, ClockFormat?>(
  options: _clockChoices,
  isCurrent: (s, format) => format == null
      ? !s.statusBar.showClock
      : s.statusBar.showClock && s.statusBar.clockFormat == format,
  apply: (s, format) => format == null
      ? s.copyWith(statusBar: s.statusBar.copyWith(showClock: false))
      : s.copyWith(
          statusBar: s.statusBar.copyWith(showClock: true, clockFormat: format),
        ),
  optionLabel: _clockChoiceLabel,
);

/// What starts a `.exe`. Empty (`Automatic`) resolves `umu-run` then `wine`
/// from `PATH`. Another command written in the configuration is kept and shown
/// as it is.
final _runnerEditor = ChoiceEditor<Settings, String>(
  options: const ['', 'umu-run', 'wine'],
  isCurrent: (s, runner) => s.sources.exeRunner == runner,
  apply: (s, runner) =>
      s.copyWith(sources: s.sources.copyWith(exeRunner: runner)),
  optionLabel: (runner, strings) => switch (runner) {
    '' => strings.text('Automatic'),
    'wine' => 'Wine',
    _ => runner,
  },
  customLabel: (s, strings) => s.sources.exeRunner,
);

/// Windows starts them by itself; other platforms have no game library.
String? _noRunner(SettingsView v) => switch (v.windowsGames) {
  'Native' => 'Not needed: Windows starts them itself',
  'Unavailable' => 'Not available on this machine',
  _ => null,
};

String autoEcoSummary(SettingsView v, Settings s, AppStrings strings) =>
    s.eco.enabled
    ? '≤ ${s.eco.thresholdPercent} % → ${s.eco.tdpWatts} W · '
          '${ecoFpsLabel(s.eco.fpsLimit, strings)}'
    : strings.text('Turned off');

String acBatterySummary(SettingsView v, Settings s, AppStrings strings) =>
    s.powerProfile.enabled
    ? '${strings.text('AC')} ${s.powerProfile.acTdpWatts} W/${s.powerProfile.acRefreshRate} Hz · '
          '${strings.text('Bat.')} ${s.powerProfile.batteryTdpWatts} W/${s.powerProfile.batteryRefreshRate} Hz'
    : strings.text('Turned off');

String _controllerCount(SettingsView v, Settings s, AppStrings strings) =>
    strings.activeControllers(v.gamepadCount);

String _ledSummary(SettingsView v, Settings s, AppStrings strings) =>
    v.capabilities.ledControl
    ? strings.text(switch (s.ledMode) {
        LedMode.off => 'Rings off',
        LedMode.accent => 'Synced to accent',
        LedMode.white => 'White rings',
      })
    : '';

String appUpdateSummary(SettingsView v, Settings s, AppStrings strings) =>
    switch (v.appUpdate) {
      AppUpdateIdle() => strings.text('Check for updates'),
      AppUpdateChecking() => strings.text('Checking…'),
      AppUpdateUpToDate() => strings.text('Up to date'),
      AppUpdateAvailable(:final update) => strings.installUpdate(
        update.version,
      ),
      AppUpdateInstalling(:final stage, :final progress) => switch (stage) {
        UpdateInstallStage.downloading =>
          progress != null
              ? strings.downloadingProgress((progress * 100).round())
              : strings.text('Downloading…'),
        UpdateInstallStage.verifying => strings.text('Verifying…'),
        UpdateInstallStage.installing => strings.text('Installing…'),
        UpdateInstallStage.restarting => strings.text('Restarting…'),
      },
      AppUpdateError(:final update) =>
        update != null
            ? strings.installUpdate(update.version)
            : strings.text('Retry'),
    };

String activityStatsSummary(SettingsView v, Settings s, AppStrings strings) {
  final stats = v.activityStats;
  if (stats.playedGamesCount == 0) return strings.text('No activity yet');
  if (stats.totalPlayTime.inMinutes >= 1) {
    return '${strings.durationCompact(stats.totalPlayTime)} · '
        '${strings.gameCount(stats.playedGamesCount)}';
  }
  return strings.gameCount(stats.playedGamesCount);
}

String externalStorageSummary(SettingsView v, Settings s, AppStrings strings) {
  final removable = v.system.volumes.where((vol) => vol.isRemovable).toList();
  if (removable.isEmpty) return strings.text('None');
  return removable
      .map(
        (vol) =>
            '${vol.label} (${strings.diskFree(vol.freeBytes, vol.totalBytes)})',
      )
      .join(' · ');
}

String systemInfoSummary(SettingsView v, Settings s, AppStrings strings) {
  final parts = <String>[
    if (v.system.operatingSystem case final os? when os.isNotEmpty)
      os
    else if (v.system.machine case final machine? when machine.isNotEmpty)
      machine,
    if (v.screenSize case final size?) strings.resolution(size),
  ];
  return parts.isEmpty ? strings.text('Unknown') : parts.join(' · ');
}

String wifiSummary(SettingsView v, Settings s, AppStrings strings) {
  switch (v.wifi) {
    case WifiUnavailable():
      return strings.text('Unavailable');
    case WifiOff():
      return strings.text('Turned off');
    case WifiReady(:final networks):
      final inUse = networks
          .where((n) => n.link != ConnectionLink.disconnected)
          .firstOrNull;
      return inUse?.ssid ?? strings.text('Not connected');
  }
}

String bluetoothSummary(SettingsView v, Settings s, AppStrings strings) {
  switch (v.bluetooth) {
    case BluetoothUnavailable() || BluetoothError():
      return strings.text('Unavailable');
    case BluetoothPoweredOff():
      return strings.text('Turned off');
    case BluetoothReady(:final devices):
      final names = devices.where((d) => d.connected).map((d) => d.name);
      return names.isEmpty ? strings.text('Not connected') : names.join(', ');
  }
}

String wireGuardSummary(SettingsView v, Settings s, AppStrings strings) {
  switch (v.wireGuard) {
    case WireGuardUnavailable():
      return strings.text('Unavailable');
    case WireGuardReady(:final tunnels):
      final names = tunnels.where((t) => t.isUp).map((t) => t.name);
      return names.isEmpty ? strings.text('Turned off') : names.join(', ');
  }
}

/// Reason a row of the machine is dimmed; null when [ready].
String? _machineReason(SettingsView v, {required bool ready}) => ready
    ? null
    : v.machine.loaded
    ? 'Not available on this machine'
    : 'In progress…';

String? _toggleReason(SystemToggleState state) => switch (state) {
  ToggleReady() => null,
  ToggleUnknown() => 'In progress…',
  ToggleUnavailable() => 'Not available on this machine',
};

String? _sensorReason(SettingsView v, PadSensor sensor) =>
    _machineReason(v, ready: v.machine.sensors[sensor] != null);

String? _refreshRateReason(SettingsView v) =>
    _machineReason(v, ready: v.machine.screenRates.isNotEmpty);

String? _noWifiRadio(SettingsView v) =>
    v.radios.wifi == null ? 'Unavailable' : null;

String? _noBluetoothRadio(SettingsView v) =>
    v.radios.bluetooth == null ? 'Unavailable' : null;

String? _noRadio(SettingsView v) =>
    v.radios.airplane == null ? 'Unavailable' : null;

String? _noWifiScan(SettingsView v) => switch (v.wifi) {
  WifiReady() => null,
  WifiOff() => 'Wi-Fi is turned off',
  WifiUnavailable() => 'Unavailable',
};

String? _noWireGuard(SettingsView v) => v.wireGuard is WireGuardUnavailable
    ? 'NetworkManager does not run here.'
    : null;

String? _noTunnel(SettingsView v) =>
    _noWireGuard(v) ??
    (v.wireGuard.tunnels.isEmpty
        ? 'No tunnel set up'
        : v.radios.airplane ?? false
        ? 'Turned off by airplane mode'
        : null);

List<WireGuardTunnel> _tunnelsOf(SettingsView v) => v.wireGuard.tunnels;

NumberEditor<SettingsView> _levelEditor(
  double? Function(MachineValues machine) read, {
  int minimum = 5,
}) => NumberEditor<SettingsView>(
  minimum: minimum,
  maximum: 100,
  step: 5,
  largeStep: 20,
  format: percentLabel,
  read: (v) => ((read(v.machine) ?? 0) * 100).round(),
  apply: (v, percent) => v,
);

MachineValues _machineOf(SettingsView v) => v.machine;

String _unavailable(SettingsView v, Settings s, AppStrings strings) =>
    strings.text('Unavailable');

bool _blanking(MachineCapabilities m) => m.screenBlanking;
bool _blankingOnBattery(MachineCapabilities m) =>
    m.screenBlanking && m.hasBattery;
bool _chargeLimit(MachineCapabilities m) => m.chargeLimit;
bool _panelSaving(MachineCapabilities m) => m.panelSaving && m.hasBattery;
bool _battery(MachineCapabilities m) => m.hasBattery;
bool _powerProfileOn(Settings s) => s.powerProfile.enabled;
bool _ecoOn(Settings s) => s.eco.enabled;
bool _guideLearning(MachineCapabilities m) => m.canLearnGuide;
bool _rumble(MachineCapabilities m) => m.rumbleControl;
bool _leds(MachineCapabilities m) => m.ledControl;
bool _controllerProfile(MachineCapabilities m) => m.hasControllerProfile;
bool _desktopMode(MachineCapabilities m) => m.hasDesktopMode;
bool _storageVolumes(MachineCapabilities m) => m.hasStorageVolumes;

/// A machine detail the backend could not read still has a row: an empty value
/// would read as a broken page rather than as a missing capability.
String _orUnknown(String? value, AppStrings strings) =>
    value ?? strings.text('Unknown');
