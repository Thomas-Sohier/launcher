part of 'settings_providers.dart';

/// The rows of a connection list, followed while something shows them.
final connectionEntriesProvider = Provider.autoDispose
    .family<List<ConnectionEntry>, ConnectionList>(
      (ref, list) => switch (list) {
        ConnectionList.wifi => wifiEntries(ref.watch(wifiStateProvider)),
        ConnectionList.bluetooth => bluetoothEntries(
          ref.watch(bluetoothStateProvider),
        ),
        ConnectionList.wireGuard => tunnelEntries(ref.watch(wireGuardProvider)),
      },
    );

/// The networks and devices laid out on the Connections page.
final connectionsHubProvider = Provider.autoDispose<ConnectionsHub>(
  (ref) => ConnectionsHub.of(
    ref.watch(wifiStateProvider),
    ref.watch(bluetoothStateProvider),
  ),
);

/// Keeps the cursor on its network or device while the page is on screen.
final connectionsHubCursorProvider = Provider.autoDispose<void>((ref) {
  ref.listen(
    connectionsHubProvider,
    (previous, next) => ref
        .read(settingsNavProvider.notifier)
        .followHub(previous ?? const ConnectionsHub(), next),
  );
});

/// Whether the page of a network shows why to stay on one access point.
final wifiHelpOpenProvider = NotifierProvider<WifiHelpNotifier, bool>(
  WifiHelpNotifier.new,
);

class WifiHelpNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;
  void close() => state = false;
}

/// Keeps the cursor on its entry while the list is on screen.
final connectionCursorProvider = Provider.autoDispose
    .family<void, ConnectionList>((ref, list) {
      ref.listen(
        connectionEntriesProvider(list),
        (previous, next) => ref
            .read(settingsNavProvider.notifier)
            .followConnections(list, previous ?? const [], next),
      );
    });

/// The page of a saved network; null once it is forgotten or out of range.
final wifiPageProvider = Provider.autoDispose.family<WifiPage?, String>((
  ref,
  ssid,
) {
  final network = ref.watch(
    wifiStateProvider.select(
      (state) => switch (state) {
        WifiReady(:final networks) =>
          networks.where((n) => n.ssid == ssid && n.saved).firstOrNull,
        WifiOff() || WifiUnavailable() => null,
      },
    ),
  );
  if (network == null) return null;
  return WifiPage(
    network,
    details: ref.watch(wifiDetailsProvider(ssid)),
    helpOpen: ref.watch(wifiHelpOpenProvider),
  );
});

/// Keeps the cursor on its row while the page of a network is on screen.
final wifiPageCursorProvider = Provider.autoDispose.family<void, String>((
  ref,
  ssid,
) {
  ref.listen(
    wifiPageProvider(ssid),
    (previous, next) => ref
        .read(settingsNavProvider.notifier)
        .followWifiPage(ssid, previous, next),
  );
});

/// Ce que la machine sait faire : décide des lignes présentes.
final machineCapabilitiesProvider = Provider.autoDispose<MachineCapabilities>((
  ref,
) {
  return MachineCapabilities(
    screenBlanking: ref.watch(screenPowerPortProvider).isSupported,
    chargeLimit: ref.watch(chargeLimitProvider.select((c) => c.isSupported)),
    panelSaving: ref.watch(panelSavingSupportedProvider).value ?? false,
    hasBattery: ref.watch(batteryStatusProvider.select((b) => b != null)),
    canLearnGuide: ref.watch(inputServiceProvider).canLearn,
    ledControl: ref.watch(ledSupportedProvider).value ?? false,
    rumbleControl: ref.watch(rumbleAvailableProvider).value ?? false,
    hasControllerProfile: ref.watch(controllerProfilePortProvider).isSupported,
    hasDesktopMode: ref.watch(desktopModeAvailableProvider).value ?? false,
    hasStorageVolumes:
        ref.watch(storageVolumesProvider).value?.isNotEmpty ?? false,
  );
});

/// The rates the screen offers, from the slowest; none when the session cannot
/// set them.
final _screenRatesProvider = Provider.autoDispose<List<int>>((ref) {
  final (rate, rates) = ref.watch(
    perfMenuProvider.select(
      (p) => (p.display.refreshRate, p.display.screenRates),
    ),
  );
  return rate == null ? const [] : ([...rates]..sort());
});

/// What the machine itself keeps, from the providers the quick menu uses.
final _machineValuesProvider = Provider.autoDispose<MachineValues>((ref) {
  final (brightness, volume) = ref.watch(
    quickSettingsProvider.select((q) => (q.brightness, q.volume)),
  );
  final sleepTimer = ref.watch(
    sleepTimerProvider.select(
      (state) => switch (state) {
        SleepTimerOff() => (0, null),
        SleepTimerActive(:final total, :final remaining) => (
          total.inMinutes,
          (remaining.inSeconds / 60).ceil(),
        ),
      },
    ),
  );
  return MachineValues(
    loaded: ref.watch(quickValuesReadProvider),
    brightness: brightness,
    externalScreen: ref.watch(onExternalScreenProvider),
    volume: volume,
    audioRoutes: ref.watch(audioRoutesProvider),
    toggles: ref.watch(systemTogglesProvider),
    sensors: ref.watch(padSensorsProvider),
    refreshRate: ref.watch(
      perfMenuProvider.select((p) => p.display.refreshRate),
    ),
    screenRates: ref.watch(_screenRatesProvider),
    controllers: ref.watch(detectedControllersProvider),
    targetGamepad: ref.watch(globalTargetGamepadProvider),
    sleepTimerMinutes: sleepTimer.$1,
    sleepTimerRemainingMinutes: sleepTimer.$2,
  );
});

/// Valeurs dynamiques pour l'écran de réglages.
/// Filtré par .select() : ignore les modifications des autres réglages.
/// autoDispose : ne garde pas le flux réseau ouvert hors des Paramètres.
final settingsViewProvider = Provider.autoDispose<SettingsView>((ref) {
  final strings = ref.watch(stringsProvider);
  final rawGuide = ref.watch(settingsProvider.select((s) => s.guideBinding));
  final gamepadCount = ref.watch(gamepadCountProvider);

  Binding guideBinding;
  try {
    guideBinding = Binding.decode(rawGuide);
  } catch (e) {
    Log.settings.warning(
      'Invalid guide binding in settingsViewProvider: "$rawGuide"',
    );
    guideBinding = Binding.defaultGuide;
  }

  final games = ref.watch(gameExecutablesProvider);
  final system = ref.watch(systemInfoProvider);
  // Only the address matters here: Wi-Fi signal bars must not rebuild Settings.
  final address = ref.watch(
    networkStatusProvider.select(
      (network) => switch (network) {
        NetworkWired(:final address) ||
        NetworkWireless(:final address) => address,
        _ => null,
      },
    ),
  );

  // Both follow the system while Settings is open.
  ref.watch(connectivityFollowerProvider);
  ref.watch(wireGuardFollowerProvider);

  return SettingsView(
    guideBinding: guideBinding,
    gamepadCount: gamepadCount,
    detectedGames: switch (games) {
      _ when games.isLoading => strings.text('Scanning…'),
      AsyncError(error: GameLibraryException(:final message)) => strings.text(
        message,
      ),
      AsyncError() => strings.text('Unavailable'),
      _ => strings.gameCount(games.value?.length ?? 0),
    },
    windowsGames: ref.watch(gameLibraryPortProvider).windowsGamesLabel,
    applications: ref.watch(
      configProvider.select((c) => c.value?.allEntries ?? const <MenuEntry>[]),
    ),
    // Loading and failure both leave the machine's rows empty, never wrong.
    system: system.value ?? const SystemInfo(),
    address: address,
    capabilities: ref.watch(machineCapabilitiesProvider),
    chargeLimit: ref.watch(chargeLimitProvider),
    energyForecast: EnergyForecast.from(
      ref.watch(energyLogProvider).value ?? const {},
      fullWattHours: ref.watch(
        batteryStatusProvider.select((battery) => battery?.fullWattHours),
      ),
    ),
    radios: ref.watch(connectivityProvider),
    wifi: ref.watch(wifiStateProvider),
    bluetooth: ref.watch(bluetoothStateProvider),
    wireGuard: ref.watch(wireGuardProvider),
    appUpdate: ref.watch(appUpdateProvider),
    // Summary row only displays totals and game count; computing without the
    // full catalogue avoids flushing catalogProviders while Settings mounts.
    activityStats: computeActivityStats(
      playTimes: ref.watch(playTimeProvider).value ?? const {},
      launchHistory: ref.watch(launchHistoryProvider).value ?? const [],
      catalogTitles: const {},
    ),
    machine: ref.watch(_machineValuesProvider),
    // Already read by the perf menu the machine values come from.
    globalProfileSettings: ref.watch(
      perfProfilesProvider.select((profiles) {
        final global = profiles.value?.global;
        return global == null
            ? 0
            : global.fields.length + global.enhancements.length;
      }),
    ),
  );
});
