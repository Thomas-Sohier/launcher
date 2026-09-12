// Layer 5 — top status bar (§5.1).
//
// Left: round avatar + user name. Right: network + clock. Battery is
// intentionally absent (home server on HDMI, §5.1). Each item is toggleable
// via settings.

import 'dart:async';

import 'package:flutter/material.dart';

import '../config/config_model.dart';
import 'layout.dart';
import 'theme.dart';

class StatusBar extends StatefulWidget {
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
  State<StatusBar> createState() => _StatusBarState();
}

class _StatusBarState extends State<StatusBar> {
  Timer? _clock;
  late String _time = _now();

  static String _now() {
    final n = DateTime.now();
    final hh = n.hour.toString().padLeft(2, '0');
    final mm = n.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 5), (_) {
      final t = _now();
      if (t != _time) setState(() => _time = t);
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.metrics;
    final s = widget.settings;
    final t = widget.theme;
    final avatar = m.statusBarHeight * 0.6;

    return SizedBox(
      height: m.statusBarHeight,
      child: Row(
        children: [
          Container(
            width: avatar,
            height: avatar,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: t.tilePlaceholder,
              border: Border.all(color: t.muted.withValues(alpha: 0.4)),
            ),
            child: Icon(Icons.person, size: avatar * 0.6, color: t.muted),
          ),
          SizedBox(width: m.safeInset * 0.4),
          Text(
            s.userName,
            style: TextStyle(
              color: t.onSurface,
              fontSize: m.statusFontSize,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
          if (s.showNetwork) ...[
            Icon(
              widget.online
                  ? (widget.wired ? Icons.lan : Icons.wifi)
                  : Icons.signal_wifi_off,
              size: m.statusFontSize * 1.1,
              color: widget.online ? t.onSurface : t.muted,
            ),
            SizedBox(width: m.safeInset * 0.3),
          ],
          if (s.showClock)
            Text(
              _time,
              style: TextStyle(
                color: t.onSurface,
                fontSize: m.statusFontSize,
                fontWeight: FontWeight.w500,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}
