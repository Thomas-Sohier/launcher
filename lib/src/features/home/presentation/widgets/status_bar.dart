// Layer 5 — top status bar (§5.1).
//
// Left: round user avatar (+ optional heading). Right: controller batteries,
// date and clock, network — in the console order. The machine's own battery
// is intentionally absent (home server on HDMI, §5.1). Each item is
// toggleable in Settings › Appearance › Status bar.

import 'dart:async';
import 'package:flutter/material.dart';

import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class StatusBar extends StatelessWidget {
  const StatusBar({
    super.key,
    required this.settings,
    required this.metrics,
    this.network = const NetworkUnknown(),
    this.batteries = const [],
    this.now = DateTime.now,
    this.heading,
  });

  final Settings settings;
  final ResponsiveMetrics metrics;
  final NetworkStatus network;
  final List<ControllerBattery> batteries;

  /// Source of the clock, injected so captures show a fixed time.
  final DateTime Function() now;

  /// Optional title shown after the avatar, e.g. the open folder.
  final Widget? heading;

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    final s = settings;
    final t = context.launcher.theme;
    final gap = SizedBox(width: m.safeInset * .45);

    // RepaintBoundary isole le raster de la barre d'état
    // des animations du carrousel/grille de jeux situées sous elle.
    return RepaintBoundary(
      child: SizedBox(
        height: m.statusBarHeight,
        child: Row(
          children: [
            // --- Section Gauche: Avatar ---
            _UserAvatar(userName: s.userName, size: m.avatarSize),
            SizedBox(width: m.safeInset * .5),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: heading ?? const SizedBox.shrink(),
              ),
            ),
            // --- Section Droite: Batteries, Horloge & Réseau ---
            if (s.showControllerBattery && batteries.isNotEmpty) ...[
              for (final (i, battery) in batteries.indexed) ...[
                if (i > 0) SizedBox(width: m.statusFontSize * .6),
                _ControllerBatteryIndicator(
                  battery: battery,
                  size: m.statusFontSize,
                ),
              ],
              gap,
            ],
            if (s.showClock) ...[
              _SelfUpdatingClock(
                fontSize: m.statusFontSize,
                color: t.onSurface,
                dateColor: t.muted,
                format: s.clockFormat,
                showDate: s.showDate,
                now: now,
              ),
              gap,
            ],
            if (s.showNetwork)
              _NetworkIcon(status: network, size: m.statusFontSize * 1.15),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// COMPOSANTS ISOLÉS
// -----------------------------------------------------------------------------

/// Round profile picture: the user's initial on a colour derived from the
/// name, like a console user icon.
class _UserAvatar extends StatelessWidget {
  const _UserAvatar({required this.userName, required this.size});

  final String userName;
  final double size;

  static const _palette = [
    Color(0xFFE6553F),
    Color(0xFFF2A230),
    Color(0xFF3FB56A),
    Color(0xFF2F9BE0),
    Color(0xFF7A5BE0),
    Color(0xFFE05B9B),
  ];

  @override
  Widget build(BuildContext context) {
    final name = userName.trim();
    final hash = name.codeUnits.fold<int>(0, (a, c) => a + c);
    final color = _palette[hash % _palette.length];
    return Semantics(
      label: name,
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color.lerp(color, Colors.white, .18)!, color],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: .9),
              width: size * .045,
            ),
          ),
          child: Center(
            child: name.isEmpty
                ? Icon(Icons.person, size: size * .62, color: Colors.white)
                : Text(
                    name.characters.first.toUpperCase(),
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: size * .5,
                      fontWeight: FontWeight.w700,
                      height: 1,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _NetworkIcon extends StatelessWidget {
  const _NetworkIcon({required this.status, required this.size});

  final NetworkStatus status;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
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
      color: offline ? theme.muted : theme.onSurface,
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
                    color: theme.danger,
                  ),
                ),
              ],
            )
          : glyph,
    );
  }
}

/// One wireless controller: a gamepad glyph and a horizontal battery, red when
/// low, with a bolt while charging.
class _ControllerBatteryIndicator extends StatelessWidget {
  const _ControllerBatteryIndicator({
    required this.battery,
    required this.size,
  });

  final ControllerBattery battery;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    final strings = context.launcher.strings;
    final low = battery.isLow && !battery.charging;
    final percent = battery.percent;
    return Semantics(
      label: [
        battery.name,
        if (percent != null) '$percent %',
        if (battery.charging) strings.text('Charging'),
      ].join(', '),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.sports_esports_rounded,
            size: size * .95,
            color: theme.onSurface,
          ),
          SizedBox(width: size * .2),
          CustomPaint(
            size: Size(size * 1.05, size * .55),
            painter: _BatteryPainter(
              fill: battery.fill,
              outline: theme.muted,
              color: low ? theme.danger : theme.onSurface,
            ),
          ),
          if (battery.charging)
            Icon(Icons.bolt_rounded, size: size * .7, color: theme.accent),
        ],
      ),
    );
  }
}

class _BatteryPainter extends CustomPainter {
  const _BatteryPainter({
    required this.fill,
    required this.outline,
    required this.color,
  });

  final double fill;
  final Color outline;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.height * .12;
    final capWidth = size.width * .08;
    final body = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - capWidth - stroke,
      size.height - stroke,
    );
    final radius = Radius.circular(size.height * .22);
    canvas.drawRRect(
      RRect.fromRectAndRadius(body, radius),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = outline,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          body.right + stroke / 2,
          size.height * .3,
          capWidth,
          size.height * .4,
        ),
        Radius.circular(capWidth / 2),
      ),
      Paint()..color = outline,
    );
    final inner = body.deflate(stroke * 1.2);
    // A sliver stays visible on an empty battery.
    final level = fill.clamp(.06, 1.0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(inner.left, inner.top, inner.width * level, inner.height),
        Radius.circular(size.height * .1),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_BatteryPainter old) =>
      old.fill != fill || old.outline != outline || old.color != color;
}

/// Horloge auto-synchronisée à la seconde exacte de changement de minute.
/// Seul ce widget reconstruit son Text, le reste de la StatusBar reste statique.
class _SelfUpdatingClock extends StatefulWidget {
  const _SelfUpdatingClock({
    required this.fontSize,
    required this.color,
    required this.dateColor,
    required this.format,
    required this.showDate,
    required this.now,
  });

  final double fontSize;
  final Color color;
  final Color dateColor;
  final ClockFormat format;
  final bool showDate;
  final DateTime Function() now;

  @override
  State<_SelfUpdatingClock> createState() => _SelfUpdatingClockState();
}

class _SelfUpdatingClockState extends State<_SelfUpdatingClock> {
  Timer? _precisionTimer;
  late DateTime _time;

  @override
  void initState() {
    super.initState();
    _time = widget.now();
    _scheduleNextMinuteTick();
  }

  static String formatTime(DateTime n, ClockFormat format) {
    final mm = n.minute.toString().padLeft(2, '0');
    return switch (format) {
      ClockFormat.h24 => '${n.hour.toString().padLeft(2, '0')}:$mm',
      ClockFormat.h12 =>
        '${n.hour % 12 == 0 ? 12 : n.hour % 12}:$mm ${n.hour < 12 ? 'AM' : 'PM'}',
    };
  }

  void _scheduleNextMinuteTick() {
    final now = widget.now();
    // Calcule les millisecondes exactes restantes jusqu'à la prochaine minute pleine (:00)
    final millisUntilNextMinute = ((60 - now.second) * 1000) - now.millisecond;

    _precisionTimer = Timer(Duration(milliseconds: millisUntilNextMinute), () {
      if (!mounted) return;
      setState(() {
        _time = widget.now();
      });
      // Une fois calé sur le début de minute, on enchaîne
      _scheduleNextMinuteTick();
    });
  }

  @override
  void dispose() {
    _precisionTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: widget.color,
      fontSize: widget.fontSize,
      fontWeight: FontWeight.w400,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final time = Text(formatTime(_time, widget.format), style: style);
    if (!widget.showDate) return time;
    final AppStrings strings = context.launcher.strings;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          strings.shortDate(_time),
          style: style.copyWith(color: widget.dateColor),
        ),
        SizedBox(width: widget.fontSize * .5),
        time,
      ],
    );
  }
}
