part of 'settings_schema.dart';

final List<CatDef> _systemCategories = [
  // --- Zone: System ----------------------------------------------------------
  CatDef(
    SettingsCategoryId.connections,
    'Connections',
    LucideIcons.wifi,
    subtitle:
        'Wi-Fi networks, band selection, access point pinning (BSSID), WireGuard and Bluetooth',
    [
      const RowDef(
        'Wireless',
        id: SettingsRowId.wireless,
        isSectionHeading: true,
      ),
      // The machine keeps these, not the configuration.
      const RowDef(
        'Wi-Fi',
        id: SettingsRowId.wifi,
        value: _unavailable,
        action: SettingsRowAction.toggleWifi,
        unavailable: _noWifiRadio,
      ),
      const RowDef(
        'Bluetooth',
        id: SettingsRowId.bluetooth,
        value: _unavailable,
        action: SettingsRowAction.toggleBluetooth,
        unavailable: _noBluetoothRadio,
        besidePrevious: true,
      ),
      const RowDef(
        'Airplane mode',
        id: SettingsRowId.airplane,
        action: SettingsRowAction.toggleAirplane,
        unavailable: _noRadio,
        besidePrevious: true,
      ),
      const RowDef(
        'Networks nearby',
        id: SettingsRowId.networksNearby,
        isSectionHeading: true,
        divided: false,
      ),
      const RowDef(
        'Refresh',
        id: SettingsRowId.refreshNetworks,
        action: SettingsRowAction.scanWifi,
        isCommand: true,
        unavailable: _noWifiScan,
      ),
      // Places taken by what is in range: see [HubSlot].
      const RowDef('Network in use', slot: HubSlot(HubList.networkInUse)),
      for (var i = 0; i < HubSlot.nearbyNetworks; i++)
        RowDef('Nearby network $i', slot: HubSlot(HubList.nearbyNetworks, i)),
      const RowDef(
        'WireGuard VPN',
        id: SettingsRowId.wireGuardVpn,
        isSectionHeading: true,
      ),
      const RowDef(
        'WireGuard',
        id: SettingsRowId.wireGuard,
        machine: MachineSetting.tunnel,
        machineEditor: TunnelEditor<SettingsView>(_tunnelsOf),
        unavailable: _noTunnel,
      ),
      const RowDef(
        'Import a .conf',
        id: SettingsRowId.importTunnel,
        icon: LucideIcons.upload,
        description: 'From local storage',
        action: SettingsRowAction.importTunnel,
        navigates: true,
        unavailable: _noWireGuard,
      ),
      const RowDef(
        'Import from phone',
        id: SettingsRowId.importTunnelFromPhone,
        icon: LucideIcons.qrCode,
        description: 'Local transfer via QR code',
        action: SettingsRowAction.importTunnelFromPhone,
        navigates: true,
        unavailable: _noWireGuard,
        besidePrevious: true,
      ),
      const RowDef(
        'Bluetooth peripherals',
        id: SettingsRowId.bluetoothPeripherals,
        isSectionHeading: true,
      ),
      for (var i = 0; i < HubSlot.bluetoothDevices; i++)
        RowDef(
          'Bluetooth device $i',
          slot: HubSlot(HubList.bluetoothDevices, i),
        ),
      // The whole lists: every network, pairing, forgetting.
      const RowDef(
        'Full lists',
        id: SettingsRowId.fullLists,
        isSectionHeading: true,
      ),
      const RowDef(
        'Wi-Fi networks',
        id: SettingsRowId.wifiNetworks,
        icon: LucideIcons.wifi,
        description: 'Every network in range, saved or not',
        value: wifiSummary,
        action: SettingsRowAction.openWifiNetworks,
        navigates: true,
      ),
      const RowDef(
        'Bluetooth devices',
        id: SettingsRowId.bluetoothDevices,
        icon: LucideIcons.bluetooth,
        description: 'Search, pair and forget a device',
        value: bluetoothSummary,
        action: SettingsRowAction.openBluetoothDevices,
        navigates: true,
      ),
      const RowDef(
        'WireGuard tunnels',
        id: SettingsRowId.wireGuardTunnels,
        icon: LucideIcons.keyRound,
        description: 'Add or remove a tunnel',
        value: wireGuardSummary,
        action: SettingsRowAction.openWireGuard,
        navigates: true,
      ),
    ],
  ),
  CatDef(
    SettingsCategoryId.system,
    'System',
    LucideIcons.cpu,
    subtitle:
        'Language, updates, service health, hardware info and Bazzite troubleshooting',
    label: 'System & device',
    [
      const RowDef('General and updates', isSectionHeading: true),
      RowDef(
        'Language',
        title: 'Interface language',
        editor: _languageEditor,
        look: RowLook.segments,
      ),
      RowDef(
        'Update channel',
        editor: _updateChannelEditor,
        look: RowLook.segments,
      ),
      const RowDef(
        'Software update',
        id: SettingsRowId.softwareUpdate,
        title: 'Search for updates',
        icon: LucideIcons.refreshCw,
        value: appUpdateSummary,
        action: SettingsRowAction.checkOrInstallUpdate,
        isCommand: true,
        description: 'GitHub Releases · Thomas-Sohier/launcher',
      ),
      const RowDef('Machine details', isSectionHeading: true),
      RowDef(
        'System information',
        id: SettingsRowId.systemInformation,
        value: systemInfoSummary,
        navigates: true,
        browsableSubPage: true,
        subRows: [
          RowDef(
            'Machine',
            figure: false,
            value: (v, s, strings) => _orUnknown(v.system.machine, strings),
          ),
          RowDef(
            'Operating system',
            figure: false,
            value: (v, s, strings) =>
                _orUnknown(v.system.operatingSystem, strings),
          ),
          RowDef(
            'Kernel',
            value: (v, s, strings) => _orUnknown(v.system.kernel, strings),
          ),
          RowDef(
            'Display',
            value: (v, s, strings) => switch (v.screenSize) {
              final size? => [
                strings.resolution(size),
                if (v.machine.refreshRate case final hz? when hz > 0) '$hz Hz',
              ].join(' · '),
              null => strings.text('Unknown'),
            },
          ),
          RowDef(
            'Disk',
            value: (v, s, strings) =>
                switch ((v.system.diskFreeBytes, v.system.diskTotalBytes)) {
                  (final free?, final total?) => strings.diskFree(free, total),
                  _ => strings.text('Unknown'),
                },
          ),
          const RowDef('External storage', value: externalStorageSummary),
          RowDef(
            'IP address',
            value: (v, s, strings) => _orUnknown(v.address, strings),
          ),
          RowDef(
            'Uptime',
            value: (v, s, strings) => switch (v.system.uptime) {
              final up? => strings.uptime(up),
              null => strings.text('Unknown'),
            },
          ),
          RowDef('Launcher version', value: (v, s, strings) => kAppVersion),
        ],
      ),
      const RowDef('Storage', isSectionHeading: true),
      const RowDef(
        'Storage volumes',
        id: SettingsRowId.storage,
        needs: _storageVolumes,
      ),
      const RowDef('Services', isSectionHeading: true),
      const RowDef(
        'System health',
        id: SettingsRowId.systemHealth,
        action: SettingsRowAction.openSystemHealth,
        navigates: true,
      ),
      const RowDef('Diagnostics & rescue', isSectionHeading: true),
      const RowDef(
        'Restart the Wi-Fi',
        title: 'Restart Wi-Fi driver',
        icon: LucideIcons.wifi,
        action: SettingsRowAction.restartWifi,
        isCommand: true,
        description: 'Reloads the Wi-Fi card if no network responds',
      ),
      const RowDef(
        'Reset controller',
        title: 'Reset controller (InputPlumber)',
        icon: LucideIcons.gamepad2,
        action: SettingsRowAction.resetController,
        isCommand: true,
        description: 'Reconnects virtual controllers and restores profiles',
      ),
      const RowDef(
        'Force stop Steam',
        icon: LucideIcons.shieldAlert,
        action: SettingsRowAction.forceStopSteam,
        isCommand: true,
        description: 'Terminates a stuck Steam client in the background',
      ),
      const RowDef(
        'Export config backup',
        title: 'Export configuration backup',
        icon: LucideIcons.hardDriveDownload,
        action: SettingsRowAction.exportConfigBackup,
        isCommand: true,
        description:
            'Copies settings, per-game profiles and history to the backup folder of the launcher',
      ),
      const RowDef(
        'Logs',
        title: 'View system logs',
        icon: LucideIcons.download,
        action: SettingsRowAction.openLogs,
        navigates: true,
        description: 'Shows the latest events of the launcher',
      ),
      const RowDef('Reset', title: '', isSectionHeading: true),
      const RowDef(
        'Reset launcher settings',
        id: SettingsRowId.resetSettings,
        icon: LucideIcons.rotateCcw,
        action: SettingsRowAction.resetInterface,
        isCommand: true,
        description: 'Interface, home and sounds go back to their defaults',
      ),
    ],
  ),
];
