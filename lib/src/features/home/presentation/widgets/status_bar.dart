// Layer 5 — top status bar (§5.1).
//
// Left: round avatar + user name. Right: network + clock. Battery is
// intentionally absent (home server on HDMI, §5.1). Each item is toggleable
// via settings.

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
  });

  final Settings settings;
  final LauncherTheme theme;
  final ResponsiveMetrics metrics;
  final bool online;
  final bool wired;

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    final s = settings;
    final t = theme;
    final avatarSize = m.statusBarHeight * 0.6;

    // RepaintBoundary isole le raster de la barre d'état
    // des animations du carrousel/grille de jeux situées sous elle.
    return RepaintBoundary(
      child: SizedBox(
        height: m.statusBarHeight,
        child: Row(
          children: [
            // --- Section Gauche: Avatar & Nom ---
            _UserBadge(
              userName: s.userName,
              avatarSize: avatarSize,
              spacing: m.safeInset * 0.4,
              fontSize: m.statusFontSize,
              theme: t,
            ),
            const Spacer(),
            // --- Section Droite: Réseau & Horloge ---
            if (s.showNetwork) ...[
              _NetworkIcon(
                online: online,
                wired: wired,
                size: m.statusFontSize * 1.1,
                theme: t,
              ),
              SizedBox(width: m.safeInset * 0.3),
            ],
            if (s.showClock)
              _SelfUpdatingClock(
                fontSize: m.statusFontSize,
                color: t.onSurface,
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

class _UserBadge extends StatelessWidget {
  const _UserBadge({
    required this.userName,
    required this.avatarSize,
    required this.spacing,
    required this.fontSize,
    required this.theme,
  });

  final String userName;
  final double avatarSize;
  final double spacing;
  final double fontSize;
  final LauncherTheme theme;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(
          dimension: avatarSize,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: theme.tilePlaceholder,
              border: Border.all(
                color: theme.muted.withValues(alpha: 0.4),
              ),
            ),
            child: Icon(
              Icons.person,
              size: avatarSize * 0.6,
              color: theme.muted,
            ),
          ),
        ),
        SizedBox(width: spacing),
        Text(
          userName,
          style: TextStyle(
            color: theme.onSurface,
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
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
    final IconData icon =
        online ? (wired ? Icons.lan : Icons.wifi) : Icons.signal_wifi_off;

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
  const _SelfUpdatingClock({
    required this.fontSize,
    required this.color,
  });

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
        fontWeight: FontWeight.w500,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}
