// Layer 5 — top status bar (§5.1).
//
// Left: round user avatar, name and machine. Centre: section filters. Right: a
// capsule with the tunnel, the network, Bluetooth, the controller batteries,
// the machine's own battery (only when it has one), the date and the clock.
// Touching it opens the quick menu. Each item is toggleable in Settings › Home
// › Status bar.

import 'package:flutter/rendering.dart';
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
    this.wireGuardTunnel,
    this.batteries = const [],
    this.battery,
    this.avatar,
    this.deviceLabel,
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

  /// Active WireGuard tunnel name; null or empty hides the indicator.
  final String? wireGuardTunnel;

  final List<ControllerBattery> batteries;

  /// The machine's own battery; null hides the indicator.
  final BatteryStatus? battery;

  /// Profile picture; [StatusBarPrefs.avatar] when null.
  final ProfileAvatar? avatar;

  /// Name of the machine, next to the user's. Omitted when null or blank.
  final String? deviceLabel;

  /// Source of the clock, injected so captures show a fixed time.
  final DateTime Function() now;

  /// Self-updating items: when given they replace [wireGuardTunnel],
  /// [batteries], [network] and [battery], so that a change in one rebuilds
  /// only its own item. Each slot brings its own spacing ([itemPadding]) and
  /// decides itself whether it is shown.
  final Widget? tunnelSlot;
  final Widget? bluetoothSlot;
  final Widget? controllerBatteriesSlot;
  final Widget? networkSlot;
  final Widget? batterySlot;

  /// Optional centered filter pill bar shown between the profile and status
  /// capsule when multiple sections are available.
  final Widget? centerSlot;

  /// Space around an item of the capsule: half the gap between two, so a
  /// hidden item leaves none.
  static EdgeInsets itemPadding(BuildContext context) =>
      EdgeInsets.symmetric(horizontal: context.style.space.sm);

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    final home = context.style.home;
    final capsule = _capsule(context);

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
                child: _profile(context),
              ),
            ),
            if (centerSlot case final center?) ...[
              SizedBox(width: home.statusBarGap),
              center,
              SizedBox(width: home.statusBarGap),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: capsule ?? const SizedBox.shrink(),
                ),
              ),
            ] else if (capsule != null) ...[
              SizedBox(width: home.statusBarGap),
              capsule,
            ],
          ],
        ),
      ),
    );
  }

  Widget _profile(BuildContext context) {
    final home = context.style.home;
    final userName = prefs.userName.trim();
    final device = deviceLabel?.trim() ?? '';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        UserAvatar(
          userName: prefs.userName,
          avatar: avatar ?? parseProfileAvatar(prefs.avatar),
          size: metrics.avatarSize,
        ),
        if (userName.isNotEmpty || device.isNotEmpty)
          SizedBox(width: home.statusBarGap),
        if (userName.isNotEmpty)
          Flexible(
            child: Text(
              userName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: home.userName,
            ),
          ),
        if (userName.isNotEmpty && device.isNotEmpty)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: context.style.space.md),
            child: Text('·', style: home.metaSeparator),
          ),
        if (device.isNotEmpty)
          Flexible(
            child: Text(
              device,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: home.deviceName,
            ),
          ),
      ],
    );
  }

  /// Null when every item is switched off or absent.
  Widget? _capsule(BuildContext context) {
    final s = prefs;
    final home = context.style.home;
    final padding = itemPadding(context);
    final size = home.statusIconSize;
    Widget item(Widget child) => Padding(padding: padding, child: child);
    final tunnel = wireGuardTunnel?.trim() ?? '';
    final items = [
      if (tunnelSlot case final slot?)
        slot
      else if (tunnel.isNotEmpty)
        item(TunnelIndicator(name: tunnel, size: size)),
      if (networkSlot case final slot?)
        slot
      else if (s.showNetwork && network is! NetworkUnknown)
        item(NetworkStatusIcon(status: network, size: size)),
      ?bluetoothSlot,
      if (controllerBatteriesSlot case final slot?)
        slot
      else if (s.showControllerBattery && batteries.isNotEmpty)
        item(ControllerBatteriesRow(batteries: batteries, size: size)),
      if (batterySlot case final slot?)
        slot
      else if (battery case final battery? when s.showBattery)
        item(
          OwnBatteryIndicator(status: battery, size: home.statusBatterySize),
        ),
      if (s.showDate)
        item(
          MinuteTicker(
            now: now,
            builder: (time) => Text(
              context.launcher.strings.shortDate(time),
              style: home.statusDate,
            ),
          ),
        ),
      if (s.showClock)
        item(
          MinuteTicker(
            now: now,
            builder: (time) =>
                Text(formatClock(time, s.clockFormat), style: home.status),
          ),
        ),
    ];
    if (items.isEmpty) return null;
    return Touchable(
      target: const TouchKey(NavKey.quickMenu),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: _StatusCapsule(
          padding: home.statusPadding - padding,
          decoration: home.statusCapsule,
          child: Row(mainAxisSize: MainAxisSize.min, children: items),
        ),
      ),
    );
  }
}

/// Draws the status capsule only while its content has non-empty size, so
/// self-updating slots that all return [SizedBox.shrink] never leave an empty
/// pill on screen and never require [StatusBar] to subscribe to their state.
class _StatusCapsule extends SingleChildRenderObjectWidget {
  const _StatusCapsule({
    required this.padding,
    required this.decoration,
    required super.child,
  });

  final EdgeInsets padding;
  final Decoration decoration;

  EdgeInsets _effectivePadding(BuildContext context) =>
      padding.add(decoration.padding).resolve(Directionality.of(context));

  @override
  _RenderStatusCapsule createRenderObject(BuildContext context) =>
      _RenderStatusCapsule(
        padding: _effectivePadding(context),
        decoration: decoration,
        configuration: createLocalImageConfiguration(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderStatusCapsule renderObject,
  ) {
    renderObject
      ..padding = _effectivePadding(context)
      ..decoration = decoration
      ..configuration = createLocalImageConfiguration(context);
  }
}

class _RenderStatusCapsule extends RenderShiftedBox {
  _RenderStatusCapsule({
    required EdgeInsets padding,
    required Decoration decoration,
    required ImageConfiguration configuration,
  }) : _padding = padding,
       _decoration = decoration,
       _configuration = configuration,
       super(null);

  EdgeInsets _padding;
  Decoration _decoration;
  ImageConfiguration _configuration;
  BoxPainter? _painter;

  set padding(EdgeInsets value) {
    if (_padding == value) return;
    _padding = value;
    markNeedsLayout();
  }

  set decoration(Decoration value) {
    if (_decoration == value) return;
    _painter?.dispose();
    _painter = null;
    _decoration = value;
    markNeedsPaint();
  }

  set configuration(ImageConfiguration value) {
    if (_configuration == value) return;
    _configuration = value;
    markNeedsPaint();
  }

  @override
  void detach() {
    _painter?.dispose();
    _painter = null;
    super.detach();
  }

  @override
  void dispose() {
    _painter?.dispose();
    _painter = null;
    super.dispose();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.constrain(Size.zero);
    final childSize = child.getDryLayout(constraints.deflate(_padding));
    if (childSize.isEmpty) return constraints.constrain(Size.zero);
    return constraints.constrain(
      Size(
        childSize.width + _padding.horizontal,
        childSize.height + _padding.vertical,
      ),
    );
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.constrain(Size.zero);
      return;
    }
    child.layout(constraints.deflate(_padding), parentUsesSize: true);
    final childParentData = child.parentData! as BoxParentData;
    if (child.size.isEmpty) {
      childParentData.offset = Offset.zero;
      size = constraints.constrain(Size.zero);
      return;
    }
    childParentData.offset = Offset(_padding.left, _padding.top);
    size = constraints.constrain(
      Size(
        child.size.width + _padding.horizontal,
        child.size.height + _padding.vertical,
      ),
    );
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (size.isEmpty) return false;
    return super.hitTest(result, position: position);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;
    (_painter ??= _decoration.createBoxPainter(
      markNeedsPaint,
    )).paint(context.canvas, offset, _configuration.copyWith(size: size));
    super.paint(context, offset);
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
            ? Icon(LucideIcons.user, size: size * .62, color: ink)
            : Text(
                name.characters.first.toUpperCase(),
                style: style.home.avatarInitial(size).copyWith(color: ink),
              ),
      ),
    );
  }
}
