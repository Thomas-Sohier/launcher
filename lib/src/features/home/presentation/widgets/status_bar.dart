// Layer 5 — top status bar (§5.1).
//
// Left: round user avatar. Centre: section names. Right, bare white glyphs as on
// the console: tunnel, network, Bluetooth, controller batteries, the machine's
// own battery, then the clock with the date under it. What is off or absent
// takes no place.
// Touching them opens the quick menu. Each item is toggleable in Settings › Home
// › Status bar.

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/battery/presentation/battery_indicators.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/home/models/status_bar_prefs.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/features/network/presentation/network_indicators.dart';
import 'package:switch_launcher/src/features/profile/models/profile_avatar.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/widgets/app_artwork.dart';
import 'package:switch_launcher/src/shared/widgets/minute_ticker.dart';

export 'package:switch_launcher/src/features/network/presentation/network_indicators.dart'
    show NetworkStatusIcon;
export 'package:switch_launcher/src/shared/widgets/minute_ticker.dart'
    show formatClock;

class StatusBar extends StatelessWidget {
  const StatusBar({
    super.key,
    required this.prefs,
    required this.metrics,
    this.network = const NetworkUnknown(),
    this.batteries = const [],
    this.battery,
    this.now = DateTime.now,
    this.tunnelSlot,
    this.bluetoothSlot,
    this.controllerBatteriesSlot,
    this.networkSlot,
    this.batterySlot,
    this.centerSlot,
  });

  final StatusBarPrefs prefs;
  final ResponsiveMetrics metrics;
  final NetworkStatus network;

  final List<ControllerBattery> batteries;

  /// The machine's own battery; null hides the indicator.
  final BatteryStatus? battery;

  /// Source of the clock, injected so captures show a fixed time.
  final DateTime Function() now;

  /// Self-updating items: when given they replace [batteries], [network] and
  /// [battery], so that a change in one rebuilds only its own item. Each slot
  /// brings its own spacing ([itemPadding]) and decides itself whether it is
  /// shown.
  final Widget? tunnelSlot;
  final Widget? bluetoothSlot;
  final Widget? controllerBatteriesSlot;
  final Widget? networkSlot;
  final Widget? batterySlot;

  /// Section names between the avatar and the status items, when there are
  /// several sections.
  final Widget? centerSlot;

  /// Space before an item, which it brings itself: a hidden one leaves none,
  /// and the last one ends on the margin.
  static EdgeInsets itemPadding(BuildContext context) =>
      EdgeInsets.only(left: context.style.home.statusItemGap);

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    final home = context.style.home;
    final status = _status(context);

    // RepaintBoundary isole le raster de la barre d'état
    // des animations du carrousel/grille de jeux situées sous elle.
    return RepaintBoundary(
      child: SizedBox(
        height: m.statusBarHeight,
        child: Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: UserAvatar(
                  userName: prefs.userName,
                  avatar: parseProfileAvatar(prefs.avatar),
                  size: m.avatarSize,
                ),
              ),
            ),
            if (centerSlot case final center?) ...[
              SizedBox(width: home.statusBarGap),
              center,
              SizedBox(width: home.statusBarGap),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: status ?? const SizedBox.shrink(),
                ),
              ),
            ] else if (status != null) ...[
              SizedBox(width: home.statusBarGap),
              status,
            ],
          ],
        ),
      ),
    );
  }

  /// Null when every item is switched off or absent.
  Widget? _status(BuildContext context) {
    final s = prefs;
    final home = context.style.home;
    final padding = itemPadding(context);
    final size = home.statusIconSize;
    Widget item(Widget child) => Padding(padding: padding, child: child);
    final items = [
      ?tunnelSlot,
      if (networkSlot case final slot?)
        slot
      else if (s.showNetwork &&
          network is! NetworkUnknown &&
          network is! NetworkOffline)
        item(NetworkStatusIcon(status: network, size: size, quiet: true)),
      ?bluetoothSlot,
      if (controllerBatteriesSlot case final slot?)
        slot
      else if (s.showControllerBattery && batteries.isNotEmpty)
        item(
          ControllerBatteriesRow(batteries: batteries, size: size, quiet: true),
        ),
      if (batterySlot case final slot?)
        slot
      else if (battery case final battery? when s.showBattery)
        item(
          OwnBatteryIndicator(
            status: battery,
            size: home.statusBatterySize,
            quiet: true,
          ),
        ),
      if (s.showClock || s.showDate)
        item(
          MinuteTicker(
            now: now,
            builder: (time) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (s.showClock)
                  Text(formatClock(time, s.clockFormat), style: home.barClock),
                if (s.showDate)
                  Text(
                    context.launcher.strings.shortDate(time),
                    style: home.barDate,
                  ),
              ],
            ),
          ),
        ),
    ];
    if (items.isEmpty) return null;
    return Touchable(
      target: const TouchKey(NavKey.quickMenu),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: Row(mainAxisSize: MainAxisSize.min, children: items),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// COMPOSANTS ISOLÉS
// -----------------------------------------------------------------------------

/// Round profile picture: the player's own image, or the initial on a colour
/// — the one they picked, else a neutral one.
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.userName,
    required this.avatar,
    required this.size,
    this.accented = false,
  });

  final String userName;
  final ProfileAvatar avatar;
  final double size;

  /// Without a picture nor a colour: drawn in the accent (Settings).
  final bool accented;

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
    final style = context.style;
    final inAccent = accented && color == null;
    final ink = inAccent ? style.colors.accent : style.colors.onSurface;
    return DecoratedBox(
      decoration: inAccent
          ? style.surfaces.profileDisc
          : style.home.avatar(color, size),
      child: Center(
        child: name.isEmpty
            ? Icon(
                LucideIcons.user,
                size: style.home.avatarGlyphSize(size),
                color: ink,
              )
            : Text(
                name.characters.first.toUpperCase(),
                style: style.home.avatarInitial(size).copyWith(color: ink),
              ),
      ),
    );
  }
}
