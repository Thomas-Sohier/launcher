// Layer 5 — home screen composition (§5.1).
//
// Assembles the Switch-replica layout inside an overscan-safe area:
// status bar (top) · tile row (centre) · dock (bottom), over an optional
// background. Rebuilds on focus/selection changes. Pure presentation — all
// input handling and lifecycle live in the shell (main.dart) and AppController.

import 'dart:io';

import 'package:flutter/material.dart';

import '../config/config_model.dart';
import 'dock.dart';
import 'focus_controller.dart';
import 'layout.dart';
import 'page_indicator.dart';
import 'status_bar.dart';
import 'theme.dart';
import 'tile_row.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.settings,
    required this.theme,
    required this.focus,
    required this.assetsRoot,
    this.online = true,
    this.wired = false,
  });

  final Settings settings;
  final LauncherTheme theme;
  final FocusController focus;
  final String assetsRoot;
  final bool online;
  final bool wired;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final metrics = ResponsiveMetrics.of(
          Size(constraints.maxWidth, constraints.maxHeight),
          overscanFraction: settings.overscanSafeAreaFraction,
          tileAspectRatio: settings.tileAspectRatio,
          cornerRadiusFraction: settings.cornerRadiusFraction,
          uiScale: settings.uiScale,
        );

        return Stack(
          fit: StackFit.expand,
          children: [
            _background(),
            Padding(
              padding: EdgeInsets.all(metrics.safeInset),
              child: AnimatedBuilder(
                animation: focus,
                builder: (context, _) {
                  final section = focus.currentSection;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      StatusBar(
                        settings: settings,
                        theme: theme,
                        metrics: metrics,
                        online: online,
                        wired: wired,
                      ),
                      if (section != null) _sectionLabel(section, metrics),
                      Expanded(
                        child: TileRow(
                          entries: section?.entries ?? const [],
                          selectedIndex: focus.tileIndex,
                          metrics: metrics,
                          theme: theme,
                          focused: focus.region == FocusRegion.tiles,
                          assetsRoot: assetsRoot,
                        ),
                      ),
                      PageIndicator(
                        count: section?.entries.length ?? 0,
                        index: focus.tileIndex,
                        metrics: metrics,
                        theme: theme,
                      ),
                      Dock(
                        actions: focus.dock,
                        selectedIndex: focus.dockIndex,
                        focused: focus.region == FocusRegion.dock,
                        metrics: metrics,
                        theme: theme,
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _sectionLabel(MenuSection section, ResponsiveMetrics m) {
    return Padding(
      padding: EdgeInsets.only(top: m.safeInset * 0.2),
      child: Text(
        section.name.toUpperCase(),
        style: TextStyle(
          color: theme.muted,
          fontSize: m.statusFontSize * 0.8,
          letterSpacing: 2,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _background() {
    final bg = settings.background;
    if (bg != null && bg.isNotEmpty) {
      final path = bg.startsWith('/') ? bg : '$assetsRoot/$bg';
      final f = File(path);
      if (f.existsSync()) {
        return Image.file(f,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _gradient());
      }
    }
    return _gradient();
  }

  Widget _gradient() {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [theme.backgroundTop, theme.backgroundBottom],
        ),
      ),
    );
  }
}
