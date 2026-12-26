// Layer 5 — top status bar (§5.1).
//
// Left: round user avatar, short date. Right: controller
// batteries, clock, network, then the machine's own battery (only when it has
// one). Each item is
// toggleable in Settings › Appearance › Status bar.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/battery/presentation/battery_indicators.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/home/models/status_bar_prefs.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/features/profile/models/profile_avatar.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/widgets/app_artwork.dart';
import 'package:switch_launcher/src/shared/widgets/minute_ticker.dart';

export 'package:switch_launcher/src/shared/widgets/minute_ticker.dart'
    show formatClock;

class StatusBar extends StatelessWidget {
  const StatusBar({
    super.key,
    required this.prefs,
    required this.metrics,
    this.network = const NetworkUnknown(),
    this.wireGuardTunnel,
    this.batteries = const [],
    this.battery,
    this.avatar,
    this.deviceLabel,
    this.now = DateTime.now,
    this.controllerBatteriesSlot,
    this.networkSlot,
    this.batterySlot,
    this.centerSlot,
  });

  final StatusBarPrefs prefs;
  final ResponsiveMetrics metrics;
  final NetworkStatus network;

  /// Active WireGuard tunnel name; null or empty hides the indicator.
  final String? wireGuardTunnel;

  final List<ControllerBattery> batteries;

  /// The machine's own battery; null hides the indicator.
  final BatteryStatus? battery;

  /// Profile picture; [StatusBarPrefs.avatar] when null.
  final ProfileAvatar? avatar;

  /// Optional real device label shown next to the user name when the date is
  /// hidden. Omitted when null or blank.
  final String? deviceLabel;

  /// Source of the clock, injected so captures show a fixed time.
  final DateTime Function() now;

  /// Self-updating items (e.g. [ControllerBatteriesSlot]): when given they
  /// replace [batteries], [network] and [battery], so that a change in one
  /// rebuilds only its own item. Each slot brings its own spacing and
  /// decides itself whether it is shown.
  final Widget? controllerBatteriesSlot;
  final Widget? networkSlot;
  final Widget? batterySlot;

  /// Optional centered filter pill bar shown between the profile and status
  /// capsule when multiple sections are available.
  final Widget? centerSlot;

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    final s = prefs;
    final style = context.style;
    final home = style.home;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final statusSize = home.statusSize;
    final gap = SizedBox(width: m.safeInset * .45);
    final userName = s.userName.trim();
    final trimmedDeviceLabel = deviceLabel?.trim();
    final hasDeviceLabel =
        trimmedDeviceLabel != null && trimmedDeviceLabel.isNotEmpty;

    final trimmedTunnel = wireGuardTunnel?.trim();
    final hasWireGuard = trimmedTunnel != null && trimmedTunnel.isNotEmpty;
    final showNetworkIcon =
        s.showNetwork && (networkSlot != null || network is! NetworkUnknown);

    final hasRightItems =
        controllerBatteriesSlot != null ||
        (s.showControllerBattery && batteries.isNotEmpty) ||
        s.showClock ||
        networkSlot != null ||
        (s.showNetwork && network is! NetworkUnknown) ||
        hasWireGuard ||
        batterySlot != null ||
        (s.showBattery && battery != null);

    final leftGroup = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _UserAvatar(
          userName: s.userName,
          avatar: avatar ?? parseProfileAvatar(s.avatar),
          size: m.avatarSize,
        ),
        if (userName.isNotEmpty) ...[
          SizedBox(width: surfaces.consoleInlineGap),
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    userName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleRowLabel.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                ),
                if (s.showDate || hasDeviceLabel) ...[
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: surfaces.consoleSmallGap * 1.25,
                    ),
                    child: Text(
                      '·',
                      style: style.text.consoleRowDescription.copyWith(
                        color: colors.textSubtle,
                      ),
                    ),
                  ),
                  Flexible(
                    child: s.showDate
                        ? MinuteTicker(
                            now: now,
                            builder: (time) => Text(
                              context.launcher.strings.shortDate(time),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: style.text.consoleRowDescription.copyWith(
                                color: colors.muted,
                              ),
                            ),
                          )
                        : Text(
                            trimmedDeviceLabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style.text.consoleRowDescription.copyWith(
                              color: colors.muted,
                            ),
                          ),
                  ),
                ],
              ],
            ),
          ),
        ] else if (s.showDate) ...[
          SizedBox(width: m.safeInset * .4),
          Flexible(
            child: MinuteTicker(
              now: now,
              builder: (time) => Text(
                context.launcher.strings.shortDate(time),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.text.consoleRowDescription.copyWith(
                  color: colors.muted,
                ),
              ),
            ),
          ),
        ],
      ],
    );

    final rightCapsule = hasRightItems
        ? FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: surfaces.consoleSectionGap * .75,
                vertical: surfaces.consoleSmallGap * 1.25,
              ),
              decoration: surfaces.consoleCard(
                focused: false,
                fill: colors.surface,
                idleBorder: colors.borderSubtle,
                borderRadius: style.radii.borderMd,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (controllerBatteriesSlot != null)
                    controllerBatteriesSlot!
                  else if (s.showControllerBattery && batteries.isNotEmpty) ...[
                    ControllerBatteriesRow(
                      batteries: batteries,
                      size: statusSize,
                    ),
                    gap,
                  ],
                  if (s.showClock) ...[
                    MinuteTicker(
                      now: now,
                      builder: (time) => Text(
                        formatClock(time, s.clockFormat),
                        style: home.status,
                      ),
                    ),
                    gap,
                  ],
                  if (networkSlot != null)
                    networkSlot!
                  else if (s.showNetwork)
                    NetworkStatusIcon(status: network, size: statusSize * 1.1),
                  if (hasWireGuard) ...[
                    if (showNetworkIcon) gap,
                    _WireGuardIndicator(
                      tunnel: trimmedTunnel,
                      size: statusSize,
                    ),
                  ],
                  if (batterySlot != null)
                    batterySlot!
                  else if (s.showBattery && battery != null) ...[
                    gap,
                    OwnBatteryIndicator(status: battery!, size: statusSize),
                  ],
                ],
              ),
            ),
          )
        : null;

    // RepaintBoundary isole le raster de la barre d'état
    // des animations du carrousel/grille de jeux situées sous elle.
    return RepaintBoundary(
      child: SizedBox(
        height: m.statusBarHeight,
        child: Row(
          children: [
            Expanded(
              child: Align(alignment: Alignment.centerLeft, child: leftGroup),
            ),
            if (centerSlot != null) ...[
              SizedBox(width: surfaces.consoleInlineGap),
              centerSlot!,
              SizedBox(width: surfaces.consoleInlineGap),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: rightCapsule ?? const SizedBox.shrink(),
                ),
              ),
            ] else if (rightCapsule != null) ...[
              SizedBox(width: surfaces.consoleInlineGap),
              rightCapsule,
            ],
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// COMPOSANTS ISOLÉS
// -----------------------------------------------------------------------------

/// Round profile picture: the player's own image, or the initial on a colour
/// — the one they picked, else one derived from the name, like a console user
/// icon.
class _UserAvatar extends StatelessWidget {
  const _UserAvatar({
    required this.userName,
    required this.avatar,
    required this.size,
  });

  final String userName;
  final ProfileAvatar avatar;
  final double size;

  @override
  Widget build(BuildContext context) {
    final name = userName.trim();
    return Semantics(
      label: name,
      child: SizedBox.square(dimension: size, child: _face(context, name)),
    );
  }

  Widget _face(BuildContext context, String name) {
    switch (avatar) {
      case ImageAvatar(:final path):
        // A picture that moved away leaves the initial: never an error
        // box in the corner of a kiosk.
        return ClipOval(
          child: AppArtwork.path(
            path: path,
            width: size,
            fallback: _initial(context, name),
          ),
        );
      case ColourAvatar(:final color):
        return _initial(context, name, color: color);
      case AutomaticAvatar():
        return _initial(context, name);
    }
  }

  Widget _initial(BuildContext context, String name, {Color? color}) {
    final hash = name.codeUnits.fold<int>(0, (a, c) => a + c);
    // The name's colour is one of the presets Settings offers, so switching to
    // "automatic" gives the same picture back.
    final base =
        color ?? profileAvatarPresets[hash % profileAvatarPresets.length].color;
    final style = context.style;
    return DecoratedBox(
      decoration: style.home.avatar(base, size),
      child: Center(
        child: name.isEmpty
            ? Icon(
                Icons.person,
                size: size * .62,
                color: style.colors.onArtwork,
              )
            : Text(
                name.characters.first.toUpperCase(),
                style: style.home.avatarInitial(size),
              ),
      ),
    );
  }
}

class NetworkStatusIcon extends StatelessWidget {
  const NetworkStatusIcon({
    super.key,
    required this.status,
    required this.size,
  });

  final NetworkStatus status;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.style.colors;
    final strings = context.launcher.strings;
    final (icon, label) = switch (status) {
      NetworkUnknown() => (null, ''),
      NetworkWired() => (Icons.settings_ethernet, 'Wired network'),
      NetworkWireless(:final bars) => (
        switch (bars) {
          1 => Icons.wifi_1_bar,
          2 => Icons.wifi_2_bar,
          _ => Icons.wifi,
        },
        'Wi-Fi',
      ),
      NetworkOffline(medium: NetworkMedium.wired) => (
        Icons.settings_ethernet,
        'Offline',
      ),
      NetworkOffline() => (Icons.wifi_off, 'Offline'),
    };
    if (icon == null) return const SizedBox.shrink();
    final offline = status is NetworkOffline;
    final glyph = Icon(
      icon,
      size: size,
      color: offline ? colors.muted : colors.onSurface,
    );
    return Semantics(
      label: strings.text(label),
      child: offline && icon == Icons.settings_ethernet
          // No struck cable in Material: a small cross marks the dead link.
          ? Stack(
              clipBehavior: Clip.none,
              children: [
                glyph,
                Positioned(
                  right: -size * .12,
                  bottom: -size * .08,
                  child: Icon(
                    Icons.close_rounded,
                    size: size * .5,
                    color: colors.danger,
                  ),
                ),
              ],
            )
          : glyph,
    );
  }
}

class _WireGuardIndicator extends StatelessWidget {
  const _WireGuardIndicator({required this.tunnel, required this.size});

  final String tunnel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    return Semantics(
      label: tunnel,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.shield_outlined, size: size * .95, color: colors.accent),
          SizedBox(width: surfaces.consoleSmallGap * .75),
          Text(
            tunnel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.text.consoleValue,
          ),
        ],
      ),
    );
  }
}
