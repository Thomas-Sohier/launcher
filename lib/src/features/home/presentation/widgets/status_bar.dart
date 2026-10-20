// Layer 5 — top status bar (§5.1).
//
// Left: round user avatar (+ optional heading). Right: clock + network, in
// the console order. Battery is intentionally absent (home server on HDMI,
// §5.1). Each item is toggleable via settings.

import 'dart:async';
import 'package:flutter/material.dart';

import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

class StatusBar extends StatelessWidget {
  const StatusBar({
    super.key,
    required this.settings,
    required this.theme,
    required this.metrics,
    this.online = true,
    this.wired = false,
    this.heading,
  });

  final Settings settings;
  final LauncherTheme theme;
  final ResponsiveMetrics metrics;
  final bool online;
  final bool wired;

  /// Optional title shown after the avatar, e.g. the open folder.
  final Widget? heading;

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    final s = settings;
    final t = theme;

    // RepaintBoundary isole le raster de la barre d'état
    // des animations du carrousel/grille de jeux situées sous elle.
    return RepaintBoundary(
      child: SizedBox(
        height: m.statusBarHeight,
        child: Row(
          children: [
            // --- Section Gauche: Avatar ---
            _UserAvatar(userName: s.userName, size: m.avatarSize, theme: t),
            SizedBox(width: m.safeInset * .5),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: heading ?? const SizedBox.shrink(),
              ),
            ),
            // --- Section Droite: Horloge & Réseau ---
            if (s.showClock) ...[
              _SelfUpdatingClock(
                fontSize: m.statusFontSize,
                color: t.onSurface,
              ),
              SizedBox(width: m.safeInset * .45),
            ],
            if (s.showNetwork)
              _NetworkIcon(
                online: online,
                wired: wired,
                size: m.statusFontSize * 1.15,
                theme: t,
              ),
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
  const _UserAvatar({
    required this.userName,
    required this.size,
    required this.theme,
  });

  final String userName;
  final double size;
  final LauncherTheme theme;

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
  const _NetworkIcon({
    required this.online,
    required this.wired,
    required this.size,
    required this.theme,
  });

  final bool online;
  final bool wired;
  final double size;
  final LauncherTheme theme;

  @override
  Widget build(BuildContext context) {
    final IconData icon = online
        ? (wired ? Icons.lan : Icons.wifi)
        : Icons.signal_wifi_off;

    return Icon(
      icon,
      size: size,
      color: online ? theme.onSurface : theme.muted,
    );
  }
}

/// Horloge auto-synchronisée à la seconde exacte de changement de minute.
/// Seul ce widget reconstruit son Text, le reste de la StatusBar reste statique.
class _SelfUpdatingClock extends StatefulWidget {
  const _SelfUpdatingClock({required this.fontSize, required this.color});

  final double fontSize;
  final Color color;

  @override
  State<_SelfUpdatingClock> createState() => _SelfUpdatingClockState();
}

class _SelfUpdatingClockState extends State<_SelfUpdatingClock> {
  Timer? _precisionTimer;
  late String _time;

  @override
  void initState() {
    super.initState();
    _time = _formatCurrentTime();
    _scheduleNextMinuteTick();
  }

  static String _formatCurrentTime() {
    final n = DateTime.now();
    final hh = n.hour.toString().padLeft(2, '0');
    final mm = n.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  void _scheduleNextMinuteTick() {
    final now = DateTime.now();
    // Calcule les millisecondes exactes restantes jusqu'à la prochaine minute pleine (:00)
    final millisUntilNextMinute = ((60 - now.second) * 1000) - now.millisecond;

    _precisionTimer = Timer(Duration(milliseconds: millisUntilNextMinute), () {
      if (!mounted) return;
      setState(() {
        _time = _formatCurrentTime();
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
    return Text(
      _time,
      style: TextStyle(
        color: widget.color,
        fontSize: widget.fontSize,
        fontWeight: FontWeight.w400,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}
