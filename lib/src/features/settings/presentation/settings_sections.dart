// Iso-maquette section widgets for System Settings (SystemSettingsScreen.tsx).
//
// Strictly uses `context.style` and `context.motion` tokens (zero hardcoded
// colours, radii, decorations, font sizes or durations). Controls without a
// dedicated backend yet keep clean local ephemeral state so every screen is
// interactive and visually faithful.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_device.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/network/models/wifi_details.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/features/network/models/wireguard_state.dart';
import 'package:switch_launcher/src/features/profile/application/activity_stats_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/settings/application/connection_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Optional subtitle key displayed under a settings category heading.
/// Localized by [ConsoleCategoryHeading] via `context.launcher.strings.text`.
String? settingsCategorySubtitle(String title) => switch (title) {
  'Performance & game profiles' =>
    'Unified Global and Per-game screen · same view as Game profile',
  'Library' =>
    'Automatic sources (Steam, Flatpak, emulation) and scanned game folders',
  'Applications' =>
    'Visual list of applications, artwork and individual launch settings',
  'Connections' =>
    'Wi-Fi networks, band selection, access point pinning (BSSID), WireGuard and Bluetooth',
  'System' =>
    'Language, updates, service health, hardware info and Bazzite troubleshooting',
  'Power & display' =>
    '8.8″ 60/144 Hz panel, smart dock, 80 % limit, AC/Battery profile and Auto Eco mode',
  'Controllers' =>
    'TrueStrike controllers, InputPlumber, Guide button, vibration and joystick LED rings',
  _ => null,
};

/// 3×2 accent colour swatch grid used in Settings › Appearance.
class AppearanceSwatchGrid extends StatefulWidget {
  const AppearanceSwatchGrid({
    super.key,
    required this.currentAccent,
    required this.focused,
    this.onSelect,
  });

  final Color currentAccent;
  final bool focused;
  final ValueChanged<Color>? onSelect;

  @override
  State<AppearanceSwatchGrid> createState() => _AppearanceSwatchGridState();
}

class _AppearanceSwatchGridState extends State<AppearanceSwatchGrid> {
  int? _hoveredIndex;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    final colors = style.colors;
    final strings = context.launcher.strings;
    const choices = settingsAccentChoices;

    Widget tileFor(int index) {
      final choice = choices[index];
      final active = widget.currentAccent.toARGB32() == choice.color.toARGB32();
      final focused = _hoveredIndex == index || (widget.focused && active);
      return Expanded(
        child: MouseRegion(
          onEnter: (_) => setState(() => _hoveredIndex = index),
          onExit: (_) => setState(() => _hoveredIndex = null),
          child: ConsoleCard(
            focused: focused,
            active: active,
            onTap: widget.onSelect == null
                ? null
                : () => widget.onSelect!(choice.color),
            child: Row(
              children: [
                ClipOval(
                  child: ColoredBox(
                    color: choice.color,
                    child: SizedBox.square(dimension: surfaces.consoleIconSize),
                  ),
                ),
                SizedBox(width: surfaces.consoleInlineGap),
                Expanded(
                  child: Text(
                    strings.text(choice.label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleTileLabel.copyWith(
                      color: active ? colors.onSurface : colors.rowLabel,
                    ),
                  ),
                ),
                if (active) ...[
                  SizedBox(width: surfaces.consoleSmallGap),
                  Icon(
                    Icons.check_rounded,
                    size: surfaces.consoleIconSize,
                    color: colors.accent,
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConsoleSectionLabel(strings.text('System accent colour')),
          SizedBox(height: surfaces.consoleSmallGap),
          Text(
            strings.text(
              'Applies uniformly to active tiles, segments, sliders, icons and Legion Go LED rings.',
            ),
            style: style.text.consoleRowDescription,
          ),
          SizedBox(height: surfaces.consoleRowGap),
          Row(
            children: [
              tileFor(0),
              SizedBox(width: surfaces.consoleRowGap),
              tileFor(1),
              SizedBox(width: surfaces.consoleRowGap),
              tileFor(2),
            ],
          ),
          SizedBox(height: surfaces.consoleRowGap),
          Row(
            children: [
              tileFor(3),
              SizedBox(width: surfaces.consoleRowGap),
              tileFor(4),
              SizedBox(width: surfaces.consoleRowGap),
              tileFor(5),
            ],
          ),
        ],
      ),
    );
  }
}

/// Display controls (`Luminosité`, `Mode nuit`) shown at the bottom of
/// Settings › Appearance. Local ephemeral state until wired to a backend.
class AppearanceDisplaySection extends StatefulWidget {
  const AppearanceDisplaySection({super.key});

  @override
  State<AppearanceDisplaySection> createState() =>
      _AppearanceDisplaySectionState();
}

class _AppearanceDisplaySectionState extends State<AppearanceDisplaySection> {
  double _brightness = 75;
  bool _nightLight = false;

  @override
  Widget build(BuildContext context) {
    final surfaces = context.style.surfaces;
    final strings = context.launcher.strings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: surfaces.consoleRowGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),
        ConsoleSectionLabel(strings.isFrench ? 'Écran' : 'Screen'),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleSliderCard(
          label: strings.text('Brightness'),
          value: _brightness,
          min: 5,
          displayValue: '${_brightness.round()} %',
          onChanged: (v) => setState(() => _brightness = v.roundToDouble()),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleToggleRow(
          label: strings.text('Night light'),
          description: strings.text('Reduces blue light in the evening'),
          checked: _nightLight,
          onTap: () => setState(() => _nightLight = !_nightLight),
        ),
      ],
    );
  }
}

/// Top user summary card for Settings › Profile.
class ProfileHeaderCard extends StatelessWidget {
  const ProfileHeaderCard({
    super.key,
    required this.userName,
    required this.activityStats,
    required this.titleCount,
    this.machineName,
  });

  final String userName;
  final ActivityStats activityStats;
  final int titleCount;
  final String? machineName;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    final trimmedName = userName.trim();
    final displayName = trimmedName.isEmpty
        ? strings.text('Unknown')
        : trimmedName;
    final initial = trimmedName.isEmpty
        ? null
        : trimmedName.characters.first.toUpperCase();
    final machineLabel = machineName?.trim();
    final hasMachine = machineLabel != null && machineLabel.isNotEmpty;
    final playtimeText = strings.durationCompact(activityStats.totalPlayTime);
    final countText = strings.isFrench
        ? '$titleCount titre${titleCount > 1 ? 's' : ''}'
        : '$titleCount title${titleCount == 1 ? '' : 's'}';
    final avatarSize = surfaces.consoleToggleWidth * 1.2;

    return Padding(
      padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
      child: ConsoleCard(
        padding: EdgeInsets.all(surfaces.consoleSectionGap),
        child: Row(
          children: [
            Container(
              width: avatarSize,
              height: avatarSize,
              alignment: Alignment.center,
              decoration: surfaces.consoleCardActive(
                focused: false,
                borderRadius: style.radii.pill(avatarSize),
              ),
              child: initial == null
                  ? Icon(
                      Icons.person_rounded,
                      size: surfaces.consoleIconSize * 1.4,
                      color: colors.accent,
                    )
                  : Text(
                      initial,
                      style: style.text.consoleScreenTitle.copyWith(
                        color: colors.accent,
                      ),
                    ),
            ),
            SizedBox(width: surfaces.consoleInlineGap * 1.5),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleTopBarTitle,
                  ),
                  if (hasMachine) ...[
                    SizedBox(height: surfaces.consoleSmallGap * .5),
                    Text(
                      machineLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.text.consoleRowDescription,
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(width: surfaces.consoleInlineGap),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  playtimeText,
                  style: style.text.consoleValue.copyWith(
                    color: colors.onSurface,
                  ),
                ),
                Text(countText, style: style.text.consoleRowDescription),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Activity stats grouped card + session toggles for Settings › Profile.
class ProfileSessionSection extends StatefulWidget {
  const ProfileSessionSection({
    super.key,
    required this.activityStats,
    this.activityRowIndex,
    this.activityRowKey,
    this.fixedSelectedRow,
    this.onOpenActivityStats,
  });

  final ActivityStats activityStats;
  final int? activityRowIndex;
  final GlobalKey? activityRowKey;
  final int? fixedSelectedRow;
  final VoidCallback? onOpenActivityStats;

  @override
  State<ProfileSessionSection> createState() => _ProfileSessionSectionState();
}

class _ProfileSessionSectionState extends State<ProfileSessionSection> {
  bool _trackPlaytime = true;
  bool _autoLogin = true;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    final games = widget.activityStats.topGames.take(4).toList();

    Widget buildActivityCard({required bool focused}) {
      final card = ConsoleCard(
        focused: focused,
        padding: EdgeInsets.zero,
        onTap: widget.onOpenActivityStats,
        child: games.isEmpty
            ? Padding(
                padding: surfaces.consoleCardPadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      strings.text('No activity yet'),
                      style: style.text.consoleRowLabel,
                    ),
                    SizedBox(height: surfaces.consoleSmallGap * .35),
                    Text(
                      strings.text(
                        'Launch games to track play time and recent sessions.',
                      ),
                      style: style.text.consoleRowDescription,
                    ),
                  ],
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (idx, g) in games.indexed) ...[
                    if (idx > 0) const Rule(),
                    Padding(
                      padding: surfaces.consoleCardPadding,
                      child: Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    g.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: style.text.consoleRowLabel,
                                  ),
                                ),
                                SizedBox(width: surfaces.consoleInlineGap),
                                Text(
                                  strings.text('Local'),
                                  style: style.text.consoleRowDescription,
                                ),
                              ],
                            ),
                          ),
                          Text(
                            strings.durationCompact(g.playTime),
                            style: style.text.consoleSubtitleMono.copyWith(
                              color: style.colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
      );
      final idx = widget.activityRowIndex;
      final wrapped = idx != null
          ? Touchable(
              target: TouchItem(TouchArea.settingsRow, idx),
              child: card,
            )
          : card;
      final key = widget.activityRowKey;
      return key == null ? wrapped : KeyedSubtree(key: key, child: wrapped);
    }

    final activityIdx = widget.activityRowIndex;
    final activityCard = activityIdx == null
        ? buildActivityCard(focused: false)
        : widget.fixedSelectedRow != null
        ? buildActivityCard(focused: widget.fixedSelectedRow == activityIdx)
        : Consumer(
            builder: (context, ref, _) {
              final focused = ref.watch(
                settingsNavProvider.select((n) => n.rowIndex == activityIdx),
              );
              return buildActivityCard(focused: focused);
            },
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleSectionLabel(strings.text('Activity statistics')),
        SizedBox(height: surfaces.consoleRowGap),
        activityCard,
        SizedBox(height: surfaces.consoleSectionGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),
        ConsoleSectionLabel(strings.text('User session')),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleToggleRow(
          label: strings.text('Local playtime tracking'),
          description: strings.text(
            'Records session duration for each application',
          ),
          checked: _trackPlaytime,
          onTap: () => setState(() => _trackPlaytime = !_trackPlaytime),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleToggleRow(
          label: strings.text('Automatic login at startup'),
          description: strings.text(
            'Opens the launcher directly without a login screen',
          ),
          checked: _autoLogin,
          onTap: () => setState(() => _autoLogin = !_autoLogin),
        ),
      ],
    );
  }
}

/// Output, volume, EQ and microphone controls for Settings › Audio.
/// Local ephemeral state until wired to a dedicated system audio port.
class AudioOutputSection extends StatefulWidget {
  const AudioOutputSection({super.key});

  @override
  State<AudioOutputSection> createState() => _AudioOutputSectionState();
}

class _AudioOutputSectionState extends State<AudioOutputSection> {
  String _output = 'speakers';
  double _volume = 65;
  String _speakerEq = 'standard';
  bool _micMuted = false;

  @override
  Widget build(BuildContext context) {
    final surfaces = context.style.surfaces;
    final strings = context.launcher.strings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConsoleSectionLabel(strings.text('Output and Legion Go speakers')),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleSegmentedControl<String>(
          label: strings.text('Output device'),
          value: _output,
          options: [
            ConsoleSegmentedOption(
              value: 'speakers',
              label: strings.text('Speakers'),
            ),
            ConsoleSegmentedOption(
              value: 'headphones',
              label: strings.text('Headphones'),
            ),
            const ConsoleSegmentedOption(value: 'hdmi', label: 'HDMI / Dock'),
          ],
          onChanged: (next) => setState(() => _output = next),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleSliderCard(
          icon: Icons.volume_up_rounded,
          label: strings.text('Master volume'),
          value: _volume,
          displayValue: '${_volume.round()} %',
          onChanged: (v) => setState(() => _volume = v.roundToDouble()),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleSegmentedControl<String>(
          label: strings.text('Built-in speaker equalizer'),
          value: _speakerEq,
          options: [
            const ConsoleSegmentedOption(value: 'standard', label: 'Standard'),
            ConsoleSegmentedOption(
              value: 'games',
              label: strings.text('Games & Voice'),
            ),
            ConsoleSegmentedOption(
              value: 'bass',
              label: strings.text('Bass +'),
            ),
          ],
          onChanged: (next) => setState(() => _speakerEq = next),
        ),
        SizedBox(height: surfaces.consoleSectionGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),
        ConsoleSectionLabel(strings.text('Input and interface effects')),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleToggleRow(
          label: strings.text('Mute microphone'),
          description: strings.text('Synced with the quick menu'),
          checked: _micMuted,
          onTap: () => setState(() => _micMuted = !_micMuted),
        ),
        SizedBox(height: surfaces.consoleRowGap),
      ],
    );
  }
}

/// Inline status bar & dock shortcut controls shown in Settings › Home.
/// Reads and writes real [Settings.statusBar] and [Settings.home] values.
class HomeStatusBarControlsSection extends StatelessWidget {
  const HomeStatusBarControlsSection({
    super.key,
    required this.settings,
    this.onUpdateSettings,
  });

  final Settings settings;
  final ValueChanged<Settings>? onUpdateSettings;

  @override
  Widget build(BuildContext context) {
    final surfaces = context.style.surfaces;
    final strings = context.launcher.strings;
    final bar = settings.statusBar;
    final clockMode = !bar.showClock
        ? 'hidden'
        : bar.clockFormat == ClockFormat.h12
        ? '12h'
        : '24h';

    void save(Settings next) => onUpdateSettings?.call(next);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: surfaces.consoleRowGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),
        ConsoleSectionLabel(strings.text('Status bar and shortcuts')),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleSegmentedControl<String>(
          label: strings.text('Clock in the status bar'),
          value: clockMode,
          options: [
            ConsoleSegmentedOption(
              value: '24h',
              label: strings.isFrench ? '24 h' : '24-hour',
            ),
            ConsoleSegmentedOption(
              value: '12h',
              label: strings.isFrench ? '12 h' : '12-hour',
            ),
            ConsoleSegmentedOption(
              value: 'hidden',
              label: strings.text('Hidden'),
            ),
          ],
          onChanged: (mode) => save(
            settings.copyWith(
              statusBar: mode == 'hidden'
                  ? bar.copyWith(showClock: false)
                  : bar.copyWith(
                      showClock: true,
                      clockFormat: mode == '12h'
                          ? ClockFormat.h12
                          : ClockFormat.h24,
                    ),
            ),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleToggleRow(
          label: strings.text('Show date'),
          checked: bar.showDate,
          onTap: () => save(
            settings.copyWith(statusBar: bar.copyWith(showDate: !bar.showDate)),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleToggleRow(
          label: strings.text('Show console battery'),
          checked: bar.showBattery,
          onTap: () => save(
            settings.copyWith(
              statusBar: bar.copyWith(showBattery: !bar.showBattery),
            ),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleToggleRow(
          label: strings.text('Show TrueStrike controller battery'),
          description: strings.text(
            'Shows left / right level (82/76 %) in the top bar',
          ),
          checked: bar.showControllerBattery,
          onTap: () => save(
            settings.copyWith(
              statusBar: bar.copyWith(
                showControllerBattery: !bar.showControllerBattery,
              ),
            ),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleToggleRow(
          label: strings.text('Desktop mode button in the dock'),
          description: strings.text(
            'Adds quick access to the KDE Plasma desktop',
          ),
          checked: settings.home.showDesktopButton,
          onTap: () => save(
            settings.copyWith(
              home: settings.home.copyWith(
                showDesktopButton: !settings.home.showDesktopButton,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shared console category heading (icon badge, optional breadcrumb parent,
/// title and subtitle) used by Settings categories and sub-views.
class ConsoleCategoryHeading extends StatelessWidget {
  const ConsoleCategoryHeading({
    super.key,
    required this.icon,
    required this.title,
    this.parent,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? parent;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final badgeSize = style.settings.headingIconSize;
    final parent = this.parent;
    return Padding(
      padding: EdgeInsets.only(
        bottom: style.settings.headingBottomPadding * .7,
      ),
      child: Row(
        children: [
          Container(
            width: badgeSize,
            height: badgeSize,
            decoration: surfaces.consoleCardActive(
              focused: false,
              borderRadius: style.radii.borderSm,
            ),
            child: Icon(
              icon,
              size: surfaces.consoleIconSize,
              color: colors.accent,
            ),
          ),
          SizedBox(width: surfaces.consoleInlineGap * 1.5),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (parent != null)
                  Touchable(
                    target: const TouchKey(NavKey.b),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.chevron_left_rounded,
                          size: surfaces.consoleChevronSize,
                          color: colors.accent,
                        ),
                        Text(parent, style: style.text.consoleRowDescription),
                      ],
                    ),
                  ),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleScreenTitle,
                ),
                if (subtitle != null)
                  Text(
                    context.launcher.strings.text(subtitle!),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleRowDescription,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Full Settings › Connections hub: 3-column radio tiles, active Wi-Fi card,
/// nearby Wi-Fi list, WireGuard VPN card + import actions, and Bluetooth
/// paired/connected devices.
class ConnectionsHubSection extends ConsumerStatefulWidget {
  const ConnectionsHubSection({
    super.key,
    this.fixedView,
    this.fixedSelectedRow,
  });

  /// Frozen state for previews; null follows the live providers.
  final SettingsView? fixedView;
  final int? fixedSelectedRow;

  @override
  ConsumerState<ConnectionsHubSection> createState() =>
      _ConnectionsHubSectionState();
}

class _ConnectionsHubSectionState extends ConsumerState<ConnectionsHubSection> {
  bool? _localAirplane;
  int _selectedTunnelIndex = 0;

  bool get _isPreview => widget.fixedView != null;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;

    final fixedView = widget.fixedView;
    final ConnectivityStatus radios = fixedView != null
        ? fixedView.radios
        : ref.watch(settingsViewProvider.select((v) => v.radios));
    final WifiState wifi = fixedView != null
        ? fixedView.wifi
        : ref.watch(settingsViewProvider.select((v) => v.wifi));
    final BluetoothState bluetooth = fixedView != null
        ? fixedView.bluetooth
        : ref.watch(settingsViewProvider.select((v) => v.bluetooth));
    final WireGuardState wireGuard = fixedView != null
        ? fixedView.wireGuard
        : ref.watch(settingsViewProvider.select((v) => v.wireGuard));
    final int? selectedRow = fixedView != null
        ? widget.fixedSelectedRow
        : ref.watch(settingsNavProvider.select((n) => n.rowIndex));

    final airplaneOn = _localAirplane ?? (radios.airplane ?? false);
    final wifiRadioOn = radios.wifi ?? (wifi is WifiReady);
    final btRadioOn = radios.bluetooth ?? (bluetooth is BluetoothReady);
    final wifiOn = wifiRadioOn && !airplaneOn && wifi is WifiReady;
    final btOn = btRadioOn && !airplaneOn && bluetooth is BluetoothReady;

    final wifiNetworks = switch (wifi) {
      WifiReady(:final networks) => networks,
      _ => const <WifiNetwork>[],
    };
    final connectedWifi = wifiOn
        ? wifiNetworks
              .where((n) => n.link == ConnectionLink.connected)
              .firstOrNull
        : null;
    final WifiDetails? connectedDetails = !_isPreview && connectedWifi != null
        ? ref.watch(wifiDetailsProvider(connectedWifi.ssid))
        : null;
    final otherNetworks = [
      for (final net in wifiNetworks)
        if (net.ssid != connectedWifi?.ssid) net,
    ];

    final btDevices = switch (bluetooth) {
      BluetoothReady(:final devices) => devices,
      _ => const <BluetoothDevice>[],
    };
    final btBusyAddress = switch (bluetooth) {
      BluetoothReady(:final busyAddress) => busyAddress,
      _ => null,
    };
    final connectedBtCount = btDevices.where((d) => d.connected).length;

    final tunnels = wireGuard.tunnels;
    final activeTunnelIndex = tunnels.indexWhere((t) => t.isUp);
    final effectiveTunnelIndex = tunnels.isEmpty
        ? -1
        : activeTunnelIndex >= 0
        ? activeTunnelIndex
        : _selectedTunnelIndex % tunnels.length;
    final currentTunnel = effectiveTunnelIndex >= 0
        ? tunnels[effectiveTunnelIndex]
        : null;

    void openWifiList() {
      if (_isPreview) return;
      ref
          .read(settingsNavProvider.notifier)
          .openConnections(ConnectionList.wifi);
      ref.read(connectionActionsProvider).refreshNetworks();
    }

    void openWifiDetail(WifiNetwork network) {
      if (_isPreview) return;
      final nav = ref.read(settingsNavProvider.notifier);
      nav.openConnections(ConnectionList.wifi);
      if (network.saved) {
        nav.openWifiNetwork(network.ssid);
      }
    }

    void toggleWifiRadio() {
      if (_isPreview) return;
      setState(() => _localAirplane = null);
      ref.read(connectionActionsProvider).switchRadio(QuickRow.wifi);
    }

    void toggleBtRadio() {
      if (_isPreview) return;
      setState(() => _localAirplane = null);
      ref.read(connectionActionsProvider).switchRadio(QuickRow.bluetooth);
    }

    void toggleAirplane() {
      if (_isPreview) return;
      if (radios.airplane != null) {
        setState(() => _localAirplane = null);
        ref.read(connectionActionsProvider).switchRadio(QuickRow.airplane);
      } else {
        setState(() => _localAirplane = !airplaneOn);
      }
    }

    void scanWifi() {
      if (_isPreview || !wifiOn) return;
      ref
          .read(connectionActionsProvider)
          .activate(const CommandEntry(ConnectionCommand.scanWifi));
    }

    void toggleTunnel(WireGuardTunnel tunnel) {
      if (_isPreview || airplaneOn) return;
      ref.read(connectionActionsProvider).activate(TunnelEntry(tunnel));
    }

    void cycleTunnel(int delta) {
      if (_isPreview || airplaneOn || tunnels.length < 2) return;
      final nextIndex =
          (effectiveTunnelIndex + delta + tunnels.length) % tunnels.length;
      setState(() => _selectedTunnelIndex = nextIndex);
      if (currentTunnel != null && currentTunnel.isUp) {
        ref
            .read(connectionActionsProvider)
            .activate(TunnelEntry(tunnels[nextIndex]));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // --- Section 1: Radios 3-column grid ---
        ConsoleSectionLabel(strings.text('Wireless')),
        SizedBox(height: surfaces.consoleRowGap),
        Row(
          children: [
            Expanded(
              child: Touchable(
                target: const TouchItem(TouchArea.settingsRow, 1),
                child: ConsoleQuickTile(
                  icon: wifiOn ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                  label: 'Wi-Fi',
                  statusLabel: airplaneOn
                      ? strings.text('Cut')
                      : wifiOn
                      ? (connectedWifi?.ssid ?? strings.text('Active'))
                      : wifi is WifiUnavailable
                      ? strings.text('Unavailable')
                      : strings.text('Inactive'),
                  active: wifiOn,
                  focused: selectedRow == 1 && connectedWifi == null,
                  onTap: toggleWifiRadio,
                ),
              ),
            ),
            SizedBox(width: surfaces.consoleRowGap),
            Expanded(
              child: Touchable(
                target: const TouchItem(TouchArea.settingsRow, 3),
                child: ConsoleQuickTile(
                  icon: Icons.bluetooth_rounded,
                  label: 'Bluetooth',
                  statusLabel: airplaneOn
                      ? strings.text('Cut')
                      : btOn
                      ? (connectedBtCount > 0
                            ? (strings.isFrench
                                  ? '$connectedBtCount connecté${connectedBtCount > 1 ? 's' : ''}'
                                  : '$connectedBtCount connected')
                            : strings.text('Active'))
                      : bluetooth is BluetoothUnavailable
                      ? strings.text('Unavailable')
                      : strings.text('Inactive'),
                  active: btOn,
                  focused: selectedRow == 3,
                  onTap: toggleBtRadio,
                ),
              ),
            ),
            SizedBox(width: surfaces.consoleRowGap),
            Expanded(
              child: ConsoleQuickTile(
                icon: Icons.airplanemode_active_rounded,
                label: strings.text('Airplane mode'),
                statusLabel: airplaneOn
                    ? strings.text('Active')
                    : strings.text('Inactive'),
                danger: airplaneOn,
                onTap: toggleAirplane,
              ),
            ),
          ],
        ),

        SizedBox(height: surfaces.consoleSectionGap),

        // --- Section 2: Wi-Fi active card + nearby networks ---
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            ConsoleSectionLabel(strings.text('Wi-Fi networks')),
            Opacity(
              opacity: wifiOn ? 1 : style.settings.disabledRowOpacity,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: wifiOn ? scanWifi : null,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.refresh_rounded,
                      size: surfaces.consoleIconSize * .78,
                      color: colors.muted,
                    ),
                    SizedBox(width: surfaces.consoleSmallGap),
                    Text(
                      strings.text('Refresh'),
                      style: style.text.consoleRowDescription.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: surfaces.consoleRowGap),

        if (!wifiOn)
          ConsoleCard(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: surfaces.consoleRowGap),
              child: Text(
                strings.text(
                  airplaneOn
                      ? 'Airplane mode is turned on. Turn it off to show Wi-Fi networks.'
                      : wifi is WifiUnavailable
                      ? 'No Wi-Fi adapter detected or NetworkManager inactive.'
                      : 'Wi-Fi is turned off. Turn it on above to list networks in range.',
                ),
                textAlign: TextAlign.center,
                style: style.text.consoleRowDescription,
              ),
            ),
          )
        else ...[
          if (connectedWifi != null) ...[
            Touchable(
              target: const TouchItem(TouchArea.settingsRow, 2),
              child: _ActiveWifiCard(
                network: connectedWifi,
                details: connectedDetails,
                strings: strings,
                focused: selectedRow == 1 || selectedRow == 2,
                onManage: () => openWifiDetail(connectedWifi),
              ),
            ),
            SizedBox(height: surfaces.consoleRowGap),
          ],
          if (otherNetworks.isNotEmpty)
            ConsoleCard(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (idx, net) in otherNetworks.indexed) ...[
                    if (idx > 0) const Rule(),
                    _NearbyWifiRow(
                      network: net,
                      strings: strings,
                      onConnect: _isPreview
                          ? null
                          : () => ref
                                .read(connectionActionsProvider)
                                .toggleWifi(net),
                      onDetails: _isPreview
                          ? null
                          : () => net.saved
                                ? openWifiDetail(net)
                                : openWifiList(),
                    ),
                  ],
                ],
              ),
            )
          else if (connectedWifi == null)
            ConsoleCard(
              child: Text(
                strings.text('No Wi-Fi networks in range.'),
                textAlign: TextAlign.center,
                style: style.text.consoleRowDescription,
              ),
            ),
        ],

        SizedBox(height: surfaces.consoleSectionGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),

        // --- Section 3: WireGuard VPN ---
        ConsoleSectionLabel(strings.text('WireGuard VPN')),
        SizedBox(height: surfaces.consoleRowGap),
        Touchable(
          target: const TouchItem(TouchArea.settingsRow, 6),
          child: ConsoleWireGuardRow(
            icon: Icons.shield_outlined,
            title: 'WireGuard',
            statusLabel: currentTunnel == null
                ? (wireGuard is WireGuardUnavailable
                      ? strings.text('Unavailable')
                      : strings.text('No tunnel'))
                : currentTunnel.isUp && !airplaneOn
                ? strings.text('Active')
                : strings.text('Inactive'),
            subtitle: currentTunnel == null
                ? strings.text('Import a .conf configuration')
                : currentTunnel.isUp && !airplaneOn
                ? '${currentTunnel.name} · ${strings.isFrench ? 'Connecté' : 'Connected'}'
                : currentTunnel.name,
            tunnelLabel: currentTunnel?.name ?? '—',
            active: currentTunnel != null && currentTunnel.isUp && !airplaneOn,
            disabled: currentTunnel == null || airplaneOn,
            focused: selectedRow == 6,
            onTap: currentTunnel == null
                ? null
                : () => toggleTunnel(currentTunnel),
            onPrev: currentTunnel == null ? null : () => cycleTunnel(-1),
            onNext: currentTunnel == null ? null : () => cycleTunnel(1),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        Row(
          children: [
            Expanded(
              child: ConsoleActionRow(
                icon: Icons.upload_file_rounded,
                label: strings.text('Import a .conf'),
                description: strings.text('From local storage'),
                onTap: _isPreview
                    ? null
                    : () => ref
                          .read(connectionActionsProvider)
                          .activate(
                            const CommandEntry(ConnectionCommand.importTunnel),
                          ),
              ),
            ),
            SizedBox(width: surfaces.consoleRowGap),
            Expanded(
              child: ConsoleActionRow(
                icon: Icons.qr_code_2_rounded,
                label: strings.text('Import from phone'),
                description: strings.text('Local transfer via QR code'),
                onTap: _isPreview
                    ? null
                    : () => ref
                          .read(connectionActionsProvider)
                          .activate(
                            const CommandEntry(
                              ConnectionCommand.importFromPhone,
                            ),
                          ),
              ),
            ),
          ],
        ),

        SizedBox(height: surfaces.consoleSectionGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),

        // --- Section 4: Bluetooth devices ---
        ConsoleSectionLabel(strings.text('Bluetooth devices')),
        SizedBox(height: surfaces.consoleRowGap),
        if (!btOn)
          Text(
            strings.text(
              airplaneOn
                  ? 'Airplane mode is turned on. Turn it off to use Bluetooth.'
                  : 'Turn on Bluetooth above to manage your controllers and headsets.',
            ),
            style: style.text.consoleRowDescription,
          )
        else if (btDevices.isEmpty)
          ConsoleCard(
            child: Text(
              strings.text('No saved Bluetooth devices.'),
              textAlign: TextAlign.center,
              style: style.text.consoleRowDescription,
            ),
          )
        else
          Touchable(
            target: const TouchItem(TouchArea.settingsRow, 4),
            child: ConsoleCard(
              padding: EdgeInsets.zero,
              focused: selectedRow == 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (idx, dev) in btDevices.indexed) ...[
                    if (idx > 0) const Rule(),
                    _BluetoothHubRow(
                      device: dev,
                      busy: dev.address == btBusyAddress,
                      strings: strings,
                      onToggle: _isPreview
                          ? null
                          : () => ref
                                .read(connectionActionsProvider)
                                .activate(BluetoothEntry(dev)),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _ActiveWifiCard extends StatelessWidget {
  const _ActiveWifiCard({
    required this.network,
    required this.details,
    required this.strings,
    required this.focused,
    required this.onManage,
  });

  final WifiNetwork network;
  final WifiDetails? details;
  final AppStrings strings;
  final bool focused;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final badgeSize = style.settings.thumbnailSize * .72;

    final activeBand =
        details?.band ??
        (network.band != WifiBand.automatic ? network.band : null);
    final bandText = activeBand != null
        ? '${strings.text(activeBand.label)} (${network.band == WifiBand.automatic ? 'Auto' : strings.text('Fixed')})'
        : strings.text(network.band.label);
    final speedText = details?.speedMbps != null
        ? (strings.isFrench
              ? '${details!.speedMbps} Mbit/s'
              : '${details!.speedMbps} Mbps')
        : null;

    return ConsoleCard(
      active: true,
      focused: focused,
      onTap: onManage,
      child: Row(
        children: [
          Container(
            width: badgeSize,
            height: badgeSize,
            decoration: surfaces.consoleSegmentedTrack,
            child: Icon(
              Icons.wifi_rounded,
              size: surfaces.consoleIconSize,
              color: colors.accent,
            ),
          ),
          SizedBox(width: surfaces.consoleInlineGap * 1.3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        network.ssid,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.consoleRowLabel.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    SizedBox(width: surfaces.consoleInlineGap),
                    Text(
                      strings.isFrench ? 'Connecté' : 'Connected',
                      style: style.text.consoleTileStatus.copyWith(
                        color: colors.accent,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: surfaces.consoleSmallGap * .4),
                Wrap(
                  spacing: surfaces.consoleSmallGap,
                  runSpacing: surfaces.consoleSmallGap * .4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      bandText,
                      style: style.text.consoleSubtitleMono.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    if (speedText != null) ...[
                      Text('·', style: style.text.consoleRowDescription),
                      Text(
                        speedText,
                        style: style.text.consoleSubtitleMono.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                    Text('·', style: style.text.consoleRowDescription),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (network.stays) ...[
                          Icon(
                            Icons.push_pin_rounded,
                            size: surfaces.consoleIconSize * .68,
                            color: colors.accent,
                          ),
                          SizedBox(width: surfaces.consoleSmallGap * .5),
                        ],
                        Text(
                          strings.text(network.stays ? 'Pinned AP' : 'Auto AP'),
                          style: style.text.consoleRowDescription.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(width: surfaces.consoleInlineGap),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onManage,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: surfaces.consoleInlineGap * 1.2,
                vertical: surfaces.consoleSmallGap * 1.1,
              ),
              decoration: surfaces.consoleSegment(selected: true),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    strings.text('Details & AP'),
                    style: style.text.consoleSegmentLabel.copyWith(
                      color: colors.accentOn,
                    ),
                  ),
                  SizedBox(width: surfaces.consoleSmallGap * .5),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: surfaces.consoleIconSize * .85,
                    color: colors.accentOn,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NearbyWifiRow extends StatelessWidget {
  const _NearbyWifiRow({
    required this.network,
    required this.strings,
    this.onConnect,
    this.onDetails,
  });

  final WifiNetwork network;
  final AppStrings strings;
  final VoidCallback? onConnect;
  final VoidCallback? onDetails;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final isBlocked =
        network.security == WifiSecurity.unsupported && !network.saved;
    final icon = switch (network.bars) {
      1 => Icons.wifi_1_bar,
      2 => Icons.wifi_2_bar,
      _ => Icons.wifi,
    };
    final iconColor = switch (network.bars) {
      3 => colors.textSecondary,
      2 => colors.muted,
      _ => colors.textSubtle,
    };
    final statusText = strings.text(
      isBlocked
          ? 'Login required'
          : network.saved
          ? 'Saved'
          : 'In range',
    );
    final bandText = _formatBandsSummary(network, strings);

    return Padding(
      padding: surfaces.consoleCardPadding,
      child: Row(
        children: [
          Icon(icon, size: surfaces.consoleIconSize, color: iconColor),
          SizedBox(width: surfaces.consoleInlineGap * 1.3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        network.ssid,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.consoleRowLabel,
                      ),
                    ),
                    if (network.security != WifiSecurity.open) ...[
                      SizedBox(width: surfaces.consoleSmallGap),
                      Icon(
                        Icons.lock_outline_rounded,
                        size: surfaces.consoleIconSize * .7,
                        color: colors.textSubtle,
                      ),
                    ],
                  ],
                ),
                SizedBox(height: surfaces.consoleSmallGap * .3),
                Wrap(
                  spacing: surfaces.consoleSmallGap,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(statusText, style: style.text.consoleRowDescription),
                    if (bandText != null) ...[
                      Text('·', style: style.text.consoleRowDescription),
                      Text(bandText, style: style.text.consoleSubtitleMono),
                    ],
                    if (network.stays) ...[
                      Text('·', style: style.text.consoleRowDescription),
                      Text(
                        strings.text('Pinned AP'),
                        style: style.text.consoleRowDescription.copyWith(
                          color: colors.accent,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          SizedBox(width: surfaces.consoleInlineGap),
          if (!isBlocked)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onConnect,
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: surfaces.consoleInlineGap * 1.1,
                  vertical: surfaces.consoleSmallGap * .9,
                ),
                decoration: surfaces.quickTile(on: false),
                child: Text(
                  strings.text('Connect'),
                  style: style.text.consoleTileStatus.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ),
          SizedBox(width: surfaces.consoleSmallGap),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onDetails,
            child: Icon(
              Icons.chevron_right_rounded,
              size: surfaces.consoleChevronSize,
              color: colors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _BluetoothHubRow extends StatelessWidget {
  const _BluetoothHubRow({
    required this.device,
    required this.busy,
    required this.strings,
    this.onToggle,
  });

  final BluetoothDevice device;
  final bool busy;
  final AppStrings strings;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final connected = device.connected;
    final title = device.name.isEmpty ? device.address : device.name;
    final status = busy
        ? strings.text('In progress…')
        : connected
        ? (strings.isFrench ? 'Connecté' : 'Connected')
        : device.paired
        ? (strings.isFrench ? 'Appairé' : 'Paired')
        : (strings.isFrench ? 'Disponible' : 'Available');

    return Padding(
      padding: surfaces.consoleCardPadding,
      child: Row(
        children: [
          Icon(
            device.isGamepad
                ? Icons.sports_esports_rounded
                : connected
                ? Icons.bluetooth_connected_rounded
                : Icons.bluetooth_rounded,
            size: surfaces.consoleIconSize,
            color: connected ? colors.accent : colors.textSubtle,
          ),
          SizedBox(width: surfaces.consoleInlineGap * 1.3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleRowLabel,
                ),
                SizedBox(height: surfaces.consoleSmallGap * .3),
                Row(
                  children: [
                    Text(status, style: style.text.consoleRowDescription),
                    if (device.batteryPercent != null) ...[
                      SizedBox(width: surfaces.consoleSmallGap),
                      Text('·', style: style.text.consoleRowDescription),
                      SizedBox(width: surfaces.consoleSmallGap),
                      Text(
                        '${device.batteryPercent} %',
                        style: style.text.consoleSubtitleMono,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          SizedBox(width: surfaces.consoleInlineGap),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: busy ? null : onToggle,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: surfaces.consoleInlineGap * 1.1,
                vertical: surfaces.consoleSmallGap * .9,
              ),
              decoration: connected
                  ? surfaces.consoleCardActive(
                      focused: false,
                      borderRadius: style.radii.borderSm,
                    )
                  : surfaces.quickTile(on: false),
              child: Text(
                connected
                    ? (strings.isFrench ? 'Connecté' : 'Connected')
                    : strings.text('Connect'),
                style: style.text.consoleTileStatus.copyWith(
                  color: connected ? colors.accent : colors.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String? _formatBandsSummary(WifiNetwork network, AppStrings strings) {
  if (network.bands.isNotEmpty) {
    final labels = [
      if (network.bands.contains(WifiBand.ghz2))
        if (strings.isFrench) '2,4' else '2.4',
      if (network.bands.contains(WifiBand.ghz5)) '5',
      if (network.bands.contains(WifiBand.ghz6)) '6',
    ];
    if (labels.isNotEmpty) return '${labels.join(' / ')} GHz';
  }
  if (network.band != WifiBand.automatic) {
    return strings.text(network.band.label);
  }
  return null;
}
